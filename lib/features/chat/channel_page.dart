import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/audio_focus.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/push/push_service.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/async_view.dart';
import '../../shared/column_sides.dart';
import '../../shared/gold_loader.dart';
import '../../shared/link_text.dart';
import '../../shared/member_photo.dart';
import '../../shared/sections.dart';
import '../../shared/side_menu.dart';
import '../../shared/ui.dart';
import '../../shared/wide_layout.dart';
import '../carta/carta_page.dart' show openPlayerCard;
import '../carte/special_cards_repository.dart';
import '../lavagna/board_model.dart';
import '../lavagna/board_painter.dart';
import '../lavagna/replay_pages.dart';
import '../moderazione/report_sheet.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import '../voce/voice_room_sheet.dart';
import 'channel_messages.dart';
import 'chat_desktop.dart';
import 'chat_repository.dart';
import 'system_messages.dart';
import 'chat_widgets.dart';
import 'emoji_picker.dart';
import 'poll.dart';
import 'poll_widgets.dart';
import 'voice_player.dart';
import 'voice_recorder.dart';

/// Conversazione di un canale, in stile Telegram (aperta anche dalle notifiche:
/// `/chat/<slug>`). Sui telefoni è a schermo intero; sugli schermi larghi sta accanto
/// all'elenco dei canali, con il menu laterale sempre visibile.
class ChannelPage extends ConsumerStatefulWidget {
  const ChannelPage({
    super.key,
    required this.slug,
    this.openVoice = false,
    this.messageId,
  });
  final String slug;

  /// Apre subito la stanza vocale (dalla notifica "stanza aperta").
  final bool openVoice;

  /// Il messaggio su cui aprirsi (dalla ricerca o da una segnalazione).
  final String? messageId;

  static void _exit(BuildContext context) =>
      context.canPop() ? context.pop() : context.go('/chat');

  @override
  ConsumerState<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends ConsumerState<ChannelPage> {
  /// La conversazione resta la stessa (testo scritto, vocale in registrazione) quando
  /// la finestra si allarga o si stringe e la pagina cambia disposizione.
  final _conversationKey = GlobalKey(debugLabel: 'conversazione');

  /// Il selettore di emoji della conversazione è aperto: "indietro" chiude prima lui.
  final _emojiOpen = ValueNotifier(false);

  @override
  void dispose() {
    _emojiOpen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slug = widget.slug;
    final wide = isWideLayout(context);
    final channels = ref.watch(channelsProvider);
    final channel = channels.value?.where((c) => c.slug == slug).firstOrNull;
    final conversation = KeyedSubtree(
      key: _conversationKey,
      child: channel != null
          // Una conversazione per canale: aprendo un altro canale (anche con
          // router.go, che riusa la pagina) si riparte da zero.
          ? _ChannelView(
              key: ValueKey(channel.id),
              channel: channel,
              openVoice: widget.openVoice,
              messageId: widget.messageId,
              embedded: wide,
              emojiOpen: _emojiOpen,
            )
          : Scaffold(
              appBar: AppBar(
                automaticallyImplyLeading: false,
                toolbarHeight: wide ? ChatDesktop.barHeight : null,
                titleSpacing: wide ? 20 : null,
                leading: wide
                    ? null
                    : IconButton(
                        tooltip: 'Indietro',
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => ChannelPage._exit(context),
                      ),
                title: const Text('CHAT'),
                bottom: const _BarBorder(),
                flexibleSpace: const Align(
                  alignment: Alignment.topCenter,
                  child: GoldRule(),
                ),
              ),
              body: AsyncView<List<Channel>>(
                value: channels,
                onRetry: () => ref.invalidate(channelsProvider),
                action: 'Canali non caricati',
                data: (_) => _ChannelUnavailable(
                  onExit: () => ChannelPage._exit(context),
                ),
              ),
            ),
    );
    // "Indietro" chiude prima il selettore di emoji. Aperta da una notifica come unica
    // pagina, poi porta all'elenco dei canali invece di chiudere l'app.
    final onlyPage = ModalRoute.of(context)?.isFirst ?? false;
    final page = wide
        ? WideSnackBars(
            child: Scaffold(
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SideMenu(
                    current: MainTab.chat,
                    onSelect: (t) => context.go(t.path),
                  ),
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: true,
                      child: ChatDesktop(
                        selectedSlug: slug,
                        conversation: conversation,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : conversation;
    return ValueListenableBuilder<bool>(
      valueListenable: _emojiOpen,
      builder: (context, emojiOpen, child) => PopScope(
        canPop: !emojiOpen && !onlyPage,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_emojiOpen.value) {
            _emojiOpen.value = false;
          } else {
            context.go('/chat');
          }
        },
        child: child!,
      ),
      child: page,
    );
  }
}

/// Il filo scuro sotto la barra in alto (sempre scura, come nelle sezioni).
class _BarBorder extends StatelessWidget implements PreferredSizeWidget {
  const _BarBorder();

  @override
  Size get preferredSize => const Size.fromHeight(1);

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppPalette.dark.border,
    child: const SizedBox(height: 1, width: double.infinity),
  );
}

class _ChannelView extends ConsumerStatefulWidget {
  const _ChannelView({
    super.key,
    required this.channel,
    required this.openVoice,
    required this.messageId,
    required this.embedded,
    required this.emojiOpen,
  });
  final Channel channel;
  final bool openVoice;
  final String? messageId;

  /// Il selettore di emoji è aperto (lo chiude anche "indietro", dalla pagina).
  final ValueNotifier<bool> emojiOpen;

  /// Accanto all'elenco dei canali (schermi larghi): niente freccia "Indietro".
  final bool embedded;

  @override
  ConsumerState<_ChannelView> createState() => _ChannelViewState();
}

class _ChannelViewState extends ConsumerState<_ChannelView> {
  /// Riparte da quello che si stava scrivendo l'ultima volta.
  late final _text = TextEditingController(
    text: ref.read(chatDraftsProvider)[_channel.id],
  );
  final _scroll = ScrollController();
  final _inputFocus = FocusNode(debugLabel: 'chat-messaggio');

  /// Il selettore di emoji aperto sotto la barra di scrittura.
  bool get _emojiOpen => widget.emojiOpen.value;

  void _emojiChanged() {
    if (mounted) setState(() {});
  }

  /// Quando compare la striscia "Connessione persa" la lista cambia posto tra i widget:
  /// con la chiave globale resta la stessa e non perde il punto in cui si era.
  final _listKey = GlobalKey(debugLabel: 'chat-messaggi');
  late final VoiceRecorder _recorder;
  late final AudioFocus _audioFocus;
  Uint8List? _image;
  ChatMessage? _replyTo;
  late bool _hasText = _text.text.trim().isNotEmpty;
  bool _showJump = false;
  DateTime? _readUpTo;

  /// Il messaggio a cui si sta andando ([_goTo]): la chiave dice quando la lista lo ha
  /// disegnato.
  ({String id, GlobalKey key})? _target;

  /// Si caricano i messaggi precedenti per arrivarci.
  bool _seeking = false;

  /// Oltre queste pagine di messaggi precedenti si mostra il messaggio da solo.
  static const _seekPages = 3;

  /// Ultima lettura prima di aprire il canale: sopra il primo messaggio arrivato dopo
  /// va il separatore "Nuovi messaggi".
  DateTime? _readBefore;
  bool _readBeforeLoaded = false;

  // Registrazione del vocale (tieni premuto il microfono).
  Timer? _recTimer;
  int _recSeconds = 0;

  /// Il dito è ancora sul microfono.
  bool _pressing = false;

  /// Il registratore sta partendo (cartella temporanea, encoder) o chiudendo il file.
  bool _starting = false;
  bool _stopping = false;
  bool _recording = false;
  bool _recCancel = false;

  /// Niente avviso in app per i messaggi del canale che si sta leggendo.
  bool _pushFilter(Map<String, dynamic> data) =>
      data['channel'] != widget.channel.slug;

  static const _noMicrophone = kIsWeb
      ? 'Serve il permesso del microfono per registrare un vocale: consentilo '
            'dal lucchetto accanto all\'indirizzo della pagina.'
      : 'Serve il permesso del microfono per registrare un vocale.';

  Channel get _channel => widget.channel;

  ChannelMessages get _conversation =>
      ref.read(messagesProvider(_channel.id).notifier);

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(voiceRecorderFactoryProvider)();
    _audioFocus = ref.read(audioFocusProvider.notifier);
    widget.emojiOpen.addListener(_emojiChanged);
    PushService.instance.shouldShowInApp = _pushFilter;
    _text.addListener(() {
      ref.read(chatDraftsProvider)[_channel.id] = _text.text;
      final has = _text.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
    _scroll.addListener(() {
      final show = _scroll.hasClients && _scroll.offset > 400;
      if (show != _showJump) setState(() => _showJump = show);
      _maybeLoadMore();
    });
    _loadReadBefore();
    if (widget.openVoice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showVoiceRoom(context, _channel);
      });
    }
    final message = widget.messageId;
    if (message != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goTo(message));
    }
  }

  @override
  void didUpdateWidget(_ChannelView old) {
    super.didUpdateWidget(old);
    // Schermi larghi: un altro messaggio trovato nello stesso canale.
    final message = widget.messageId;
    if (message != null && message != old.messageId) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _goTo(message, fromBottom: true),
      );
    }
  }

  @override
  void dispose() {
    // Con router.go da un canale all'altro la pagina nuova parte prima che questa si
    // chiuda: il filtro si toglie solo se è ancora il nostro.
    if (PushService.instance.shouldShowInApp == _pushFilter) {
      PushService.instance.shouldShowInApp = null;
    }
    _recTimer?.cancel();
    if (_recording) {
      // I provider non si cambiano mentre i widget si smontano: subito dopo.
      final focus = _audioFocus;
      scheduleMicrotask(() {
        try {
          focus.release(AudioUse.registrazioneVocale);
        } catch (_) {}
      });
    }
    _recorder.dispose();
    widget.emojiOpen.removeListener(_emojiChanged);
    _inputFocus.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadReadBefore() async {
    DateTime? readBefore;
    try {
      readBefore = await ref
          .read(chatRepositoryProvider)
          .lastReadAt(_channel.id);
    } catch (_) {
      // Senza l'ultima lettura niente separatore, ma il canale si segna letto lo stesso.
    }
    if (!mounted) return;
    setState(() {
      _readBefore = readBefore;
      _readBeforeLoaded = true;
    });
  }

  void _markRead(ChannelHistory history) {
    // Dopo una riconnessione mancano dei messaggi: si segna letto quando arrivano,
    // non prima (si segnerebbero anche quelli mai caricati).
    if (!_readBeforeLoaded || history.gap) return;
    // L'ora del server del messaggio più recente arrivato (quelli in invio da qui hanno
    // ancora l'ora del telefono, che può essere sbagliata).
    final newest = history.messages
        .where((m) => !m.isLocal)
        .firstOrNull
        ?.createdAt;
    if (newest == null || (_readUpTo != null && !newest.isAfter(_readUpTo!))) {
      return;
    }
    _readUpTo = newest;
    unawaited(_saveRead(newest));
  }

  Future<void> _saveRead(DateTime until) async {
    try {
      await ref
          .read(chatRepositoryProvider)
          .markRead(_channel.id, until: until);
    } catch (_) {
      // Si riprova con il prossimo messaggio (o alla prossima apertura).
    }
  }

  /// Vicino al messaggio più vecchio caricato (in cima): la pagina precedente.
  void _maybeLoadMore() {
    if (!mounted || !_scroll.hasClients) return;
    final history = ref.read(messagesProvider(_channel.id)).value;
    if (history == null ||
        !history.hasMore ||
        history.loadingMore ||
        history.loadMoreFailed) {
      return;
    }
    if (_scroll.position.extentAfter > 800) return;
    _conversation.loadMore();
  }

  void _notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  /// Sul computer (browser o app per Mac) la tastiera è sempre lì: il selettore di emoji
  /// le sta accanto invece di prenderne il posto.
  static bool get _onDesktop => const {
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  }.contains(defaultTargetPlatform);

  /// Apre o chiude il selettore di emoji: sui telefoni prende il posto della tastiera.
  void _toggleEmoji() {
    widget.emojiOpen.value = !_emojiOpen;
    if (!_emojiOpen) {
      _inputFocus.requestFocus();
    } else if (!_onDesktop) {
      _inputFocus.unfocus();
    }
  }

  /// Mette [emoji] dove sta il cursore (al posto del testo selezionato).
  void _insertEmoji(String emoji) {
    final value = _text.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final text = value.text.replaceRange(start, end, emoji);
    if (text.characters.length > _maxMessageLength) return;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  static const _maxMessageLength = 2000;

  /// Risponde a [m]: si comincia subito a scrivere.
  void _reply(ChatMessage m) {
    setState(() => _replyTo = m);
    if (_emojiOpen && !_onDesktop) widget.emojiOpen.value = false;
    _inputFocus.requestFocus();
  }

  /// Reagisce a [m] con [emoji] (null: toglie la propria reazione).
  Future<void> _react(ChatMessage m, String? emoji) async {
    Haptics.tap();
    try {
      await _conversation.react(m.id, emoji);
    } catch (e) {
      _notice(friendlyError(e, action: 'Reazione non salvata'));
    }
  }

  /// Va al messaggio [id] e lo fa lampeggiare. Se non è tra quelli caricati si provano
  /// alcune pagine precedenti; oltre si mostra da solo, per intero, in un foglio.
  /// Si cerca verso l'alto da dove si è (chi è citato viene sempre prima di chi cita),
  /// o dal fondo con [fromBottom].
  Future<void> _goTo(String id, {bool fromBottom = false}) async {
    if (!mounted) return;
    final provider = messagesProvider(_channel.id);
    ChatMessage? loaded() =>
        ref.read(provider).value?.messages.where((m) => m.id == id).firstOrNull;
    // Pagina appena aperta: si aspetta che ci sia qualcosa da scorrere (vedi _messages).
    if (ref.read(provider).value == null) {
      try {
        await ref.read(provider.future);
      } catch (_) {
        return; // Lo dice già la pagina, con "Riprova".
      }
    }
    var blocked = const <String>{};
    try {
      blocked = await ref.read(blockedMembersProvider.future);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _seeking = true);
    for (var page = 0; page < _seekPages && loaded() == null; page++) {
      final history = ref.read(provider).value;
      if (history == null || !history.hasMore || history.loadMoreFailed) break;
      await _conversation.loadMore();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    ChatMessage? message = loaded();
    final far = message == null;
    try {
      message ??= await ref.read(chatRepositoryProvider).message(id);
    } catch (e) {
      if (mounted) setState(() => _seeking = false);
      _notice(friendlyError(e, action: 'Messaggio non caricato'));
      return;
    }
    if (!mounted) return;
    setState(() => _seeking = false);
    if (message == null) {
      _notice('Il messaggio non c\'è più.');
    } else if (message.hiddenFor(blocked)) {
      _notice('Il messaggio è di una persona che hai bloccato.');
    } else if (far || !await _scrollTo(id, fromBottom: fromBottom)) {
      if (mounted) _showWhole(message);
    }
  }

  /// La lista disegna solo i messaggi intorno a quelli che si vedono: si sale di uno
  /// schermo alla volta finché compare [id]. False se non lo si trova.
  Future<bool> _scrollTo(String id, {required bool fromBottom}) async {
    final key = GlobalKey();
    setState(() => _target = (id: id, key: key));
    // In cima ci si ferma un paio di fotogrammi: la misura della lista è una stima.
    for (var top = 0; top < 3;) {
      await WidgetsBinding.instance.endOfFrame;
      // Pagina chiusa, o intanto si va a un altro messaggio.
      if (!mounted || _target?.key != key) return true;
      final spot = key.currentContext;
      if (spot != null && spot.mounted) {
        // Se si vede già tutto non ci si muove: basta il lampo.
        final row = spot.findRenderObject()!;
        final viewport = RenderAbstractViewport.of(row);
        final low = viewport.getOffsetToReveal(row, 1).offset;
        final high = viewport.getOffsetToReveal(row, 0).offset;
        final now = _scroll.position.pixels;
        if (now < low || now > high) {
          await Scrollable.ensureVisible(
            spot,
            alignment: .5,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
        return true;
      }
      if (!_scroll.hasClients) {
        top++;
        continue;
      }
      final position = _scroll.position;
      if (fromBottom) {
        fromBottom = false;
        position.jumpTo(0);
        continue;
      }
      if (position.pixels >= position.maxScrollExtent) top++;
      position.jumpTo(
        math.min(
          position.pixels + position.viewportDimension,
          position.maxScrollExtent,
        ),
      );
    }
    return false;
  }

  /// Finito un vocale parte da solo quello subito dopo, se anche quello è un vocale.
  void _playNext(String finished) {
    final messages = ref.read(messagesProvider(_channel.id)).value?.messages;
    final blocked = ref.read(blockedMembersProvider).value ?? const <String>{};
    final shown = [
      for (final m in messages ?? const <ChatMessage>[])
        if (!m.hiddenFor(blocked)) m,
    ];
    // Dal più recente al più vecchio: quello dopo viene prima. Non trovarlo vuol dire
    // che era di un altro canale, lasciato mentre suonava.
    final at = shown.indexWhere((m) => m.id == finished);
    if (at < 1) return;
    final next = shown[at - 1];
    if (next.audioPath == null || next.isReplay) return;
    _toggleVoice(context, ref, next);
  }

  void _showWhole(ChatMessage message) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _WholeMessage(message),
  );

  void _jumpToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _image = bytes);
  }

  /// Il messaggio compare subito nella conversazione (anche se il tempo reale è giù) e
  /// la barra si libera; se non parte resta "non inviato" e si riprova toccandolo.
  Future<void> _send({Uint8List? audio, int? seconds}) async {
    if (!mounted) return;
    final body = audio == null ? _text.text.trim() : '';
    final image = audio == null ? _image : null;
    if (body.isEmpty && image == null && audio == null) return;
    final reply = _replyTo;
    final conversation = _conversation;
    final channel = _channel;
    if (audio == null) _text.clear();
    setState(() {
      if (audio == null) _image = null;
      _replyTo = null;
    });
    Haptics.light();
    _jumpToBottom();
    _report(
      await conversation.send(
        body: body.isEmpty ? null : body,
        image: image,
        audio: audio,
        durationS: seconds,
        replyTo: reply?.id,
      ),
      channel,
    );
  }

  /// Il foglio "Nuovo sondaggio"; il sondaggio parte come un messaggio (subito nella
  /// conversazione, "non inviato" se non parte).
  Future<void> _createPoll() async {
    final draft = await showPollComposer(context);
    if (draft == null || !mounted) return;
    final conversation = _conversation;
    final channel = _channel;
    Haptics.light();
    _jumpToBottom();
    _report(
      await conversation.send(
        body: draft.question,
        meta: ChatPoll.meta(draft.options, multiple: draft.multiple),
      ),
      channel,
    );
  }

  Future<void> _closePoll(ChatMessage m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Chiudere il sondaggio?'),
        content: const Text('Nessuno potrà più votare. I risultati restano.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final conversation = _conversation;
    try {
      conversation.updated(await ref.read(chatRepositoryProvider).closePoll(m));
      Haptics.confirm();
    } catch (e) {
      _notice(friendlyError(e, action: 'Sondaggio non chiuso'));
    }
  }

  Future<void> _retry(ChatMessage m) async {
    final channel = _channel;
    _report(await _conversation.retry(m.id), channel);
  }

  /// Com'è andato un invio. L'invio continua anche uscendo dalla conversazione: se
  /// non parte lo si dice lo stesso, e il messaggio resta nel canale da riprovare.
  void _report(SendReport report, Channel channel) {
    final error = report.error;
    if (!mounted) {
      if (error != null) {
        showAppMessage(
          'Messaggio in ${channel.name} non inviato: riapri la conversazione '
          'e toccalo per riprovare.',
          duration: const Duration(seconds: 6),
        );
      }
      return;
    }
    if (report.quoteDropped) {
      _notice(
        'Il messaggio citato è stato eliminato: inviato senza citazione.',
      );
    }
    final refused = report.refused;
    if (refused != null && _text.text.isEmpty && _image == null) {
      // Riprovare uguale non serve: torna nella riga di scrittura, da correggere.
      _conversation.discard(refused.id);
      setState(() {
        _text.text = refused.body!;
        _image = refused.localImage;
        _replyTo = ref
            .read(messagesProvider(channel.id))
            .value
            ?.messages
            .where((m) => m.id == refused.replyTo)
            .firstOrNull;
      });
    }
    if (error != null) {
      _notice(friendlyError(error, action: 'Messaggio non inviato'));
    }
  }

  /// Sul computer (browser o app per Mac) Invio manda il messaggio, come nelle chat da
  /// scrivania; Maiusc+Invio va a capo. Sul telefono Invio resta "a capo".
  KeyEventResult _enterSends(FocusNode node, KeyEvent event) {
    const desktop = {
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    };
    final enter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (event is! KeyDownEvent ||
        !enter ||
        !desktop.contains(defaultTargetPlatform) ||
        HardwareKeyboard.instance.isShiftPressed ||
        // Si sta componendo un carattere (accenti, tastiere asiatiche).
        _text.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    _send();
    return KeyEventResult.handled;
  }

  /// Tocco sul microfono: il permesso si chiede qui, fuori dalla pressione lunga (il
  /// dialogo del sistema la interromperebbe e il vocale partirebbe a dito alzato).
  Future<void> _micTapped() async {
    final allowed = await _recorder.hasPermission(request: true);
    _notice(
      allowed
          ? 'Tieni premuto per registrare un vocale, rilascia per inviarlo.'
          : _noMicrophone,
    );
  }

  Future<void> _startRecording() async {
    if (_recording || _starting || _stopping) return;
    _pressing = true;
    _starting = true;
    bool started;
    try {
      started = await _recorder.start(requestPermission: false);
    } catch (_) {
      started = false;
    } finally {
      _starting = false;
    }
    if (!mounted) {
      if (started) unawaited(_recorder.cancel());
      return;
    }
    if (!started) {
      _notice('Tocca il microfono per dare il permesso di registrare.');
      return;
    }
    if (!_pressing) {
      // Il dito si è alzato mentre il registratore partiva: niente vocale.
      await _recorder.cancel();
      return;
    }
    _audioFocus.claim(AudioUse.registrazioneVocale);
    Haptics.medium();
    setState(() {
      _recording = true;
      _recCancel = false;
      _recSeconds = 0;
    });
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _recSeconds++);
      if (_recSeconds >= maxVoiceSeconds) _finishRecording(send: true);
    });
  }

  Future<void> _finishRecording({required bool send}) async {
    // Se il registratore sta ancora partendo ci pensa _startRecording.
    if (!_recording) return;
    _recTimer?.cancel();
    setState(() => _recording = false);
    _audioFocus.release(AudioUse.registrazioneVocale);
    final keep = send && !_recCancel;
    ({Uint8List bytes, int seconds, String path})? result;
    _stopping = true;
    try {
      if (keep) {
        result = await _recorder.stop();
      } else {
        await _recorder.cancel();
      }
    } catch (_) {
      result = null;
    } finally {
      _stopping = false;
    }
    if (!keep) return;
    if (result == null) {
      _notice('Tieni premuto il microfono per registrare un vocale.');
      return;
    }
    await _send(audio: result.bytes, seconds: result.seconds);
  }

  Future<void> _toggleMute(bool muted) async {
    final c = _channel;
    try {
      await ref.read(chatRepositoryProvider).setMuted(c.id, !muted);
    } catch (e) {
      _notice(friendlyError(e, action: 'Notifiche non cambiate'));
      return;
    }
    if (!mounted) return;
    ref.invalidate(mutedChannelsProvider);
    _notice(
      muted
          ? 'Notifiche di ${c.name} riattivate.'
          : 'Canale silenziato: niente notifiche da ${c.name}.',
    );
  }

  Future<void> _confirmDelete(ChatMessage m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminare il messaggio?'),
        content: const Text('Sparisce per tutti e non si può recuperare.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      // Sparisce dalla conversazione appena il server conferma.
      await ref.read(chatRepositoryProvider).delete(m);
    } catch (e) {
      _notice(friendlyError(e, action: 'Messaggio non eliminato'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final channel = _channel;
    // Un altro audio prende il posto (un vocale da ascoltare, la stanza vocale):
    // la registrazione si annulla.
    ref.listen(audioFocusProvider, (_, uses) {
      if (_recording && !uses.contains(AudioUse.registrazioneVocale)) {
        _finishRecording(send: false);
      }
    });
    ref.listen(voicePlayerProvider.select((s) => s.finished), (_, finished) {
      if (finished != null) _playNext(finished);
    });
    // Il messaggio a cui si sta rispondendo è stato eliminato: via la citazione.
    ref.listen(messagesProvider(channel.id), (_, next) {
      final reply = _replyTo;
      final deleted = next.value?.deleted ?? const {};
      if (reply != null && deleted.contains(reply.id)) {
        setState(() => _replyTo = null);
        _notice('Il messaggio a cui rispondevi è stato eliminato.');
      }
    });
    // Chi scriveva è stato bloccato: via anche la risposta a un suo messaggio.
    ref.listen(blockedMembersProvider, (_, next) {
      if (_replyTo?.hiddenFor(next.value ?? const {}) ?? false) {
        setState(() => _replyTo = null);
      }
    });
    final muted =
        ref.watch(mutedChannelsProvider).value?.contains(channel.id) ?? false;
    final canWrite =
        !channel.direttivoWrites ||
        (ref.watch(profileProvider).value?.isDirettivo ?? false);

    final p = context.pal;
    // La barra in alto è sempre scura: colori fissi della tavola 13.
    const bar = AppPalette.dark;
    final messages = Stack(
      children: [
        _messages(canWrite: canWrite),
        if (_seeking)
          const Positioned(top: 12, left: 0, right: 0, child: _SeekingNote()),
        if (_showJump)
          Positioned(
            right: 12,
            bottom: 12,
            child: FloatingActionButton.small(
              tooltip: 'Torna in fondo',
              backgroundColor: p.surfaceHigh,
              foregroundColor: p.text,
              elevation: 1,
              shape: CircleBorder(side: BorderSide(color: p.border)),
              onPressed: _jumpToBottom,
              child: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
          ),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: ChatDesktop.barHeight,
        titleSpacing: widget.embedded ? 20 : 0,
        leadingWidth: 52,
        leading: widget.embedded
            ? null
            : IconButton(
                tooltip: 'Indietro',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => ChannelPage._exit(context),
              ),
        title: Row(
          children: [
            ChannelTile(
              channel: channel,
              size: 38,
              radius: 12,
              highlighted: true,
              palette: bar,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    channel.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: bodyFont,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: MilanacColors.ivory,
                    ),
                  ),
                  Text(
                    channel.audience,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: bodyFont,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0,
                      color: bar.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          VoiceRoomButton(channel: channel),
          IconButton(
            tooltip: muted ? 'Riattiva le notifiche' : 'Silenzia il canale',
            icon: Icon(
              muted
                  ? Icons.notifications_off_rounded
                  : Icons.notifications_none_rounded,
              size: 22,
              color: MilanacColors.ivoryMuted,
            ),
            onPressed: () => _toggleMute(muted),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const _BarBorder(),
        flexibleSpace: const Align(
          alignment: Alignment.topCenter,
          child: GoldRule(),
        ),
      ),
      body: widget.embedded
          // Accanto all'elenco: i messaggi stanno in una colonna al centro, le fasce
          // in basso (scrittura, "solo il Direttivo") sono larghe quanto il riquadro.
          ? Column(
              children: [
                _Centered(child: VoiceRoomBanner(channel: channel)),
                Expanded(
                  child: ContentWidth(
                    maxWidth: ChatDesktop.conversationWidth,
                    child: messages,
                  ),
                ),
                if (canWrite)
                  _composer()
                else
                  const _ReadOnlyNote(centered: true),
              ],
            )
          : ContentWidth(
              child: Column(
                children: [
                  VoiceRoomBanner(channel: channel),
                  Expanded(child: messages),
                  if (canWrite) _composer() else const _ReadOnlyNote(),
                ],
              ),
            ),
    );
  }

  /// [canWrite]: si può rispondere ai messaggi (in Comunicazioni solo il Direttivo).
  Widget _messages({required bool canWrite}) {
    final c = _channel;
    final me = ref.watch(profileProvider).value;
    final members = {
      for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
        m.id: m,
    };
    final provider = messagesProvider(c.id);
    final blocks = ref.watch(blockedMembersProvider);
    final blocked = blocks.value ?? const <String>{};
    // Anche se il tempo reale cade per un momento la conversazione resta (con la
    // striscia "Connessione persa"), senza perdere il punto in cui si era.
    return AsyncView<ChannelHistory>(
      value: ref.watch(provider),
      onRetry: () => ref.invalidate(provider),
      action: 'Messaggi non caricati',
      data: (history) {
        // Finché non si sa chi è bloccato non si mostra niente: i suoi messaggi
        // comparirebbero per un attimo. Se l'elenco non arriva si legge lo stesso.
        if (blocks.isLoading && !blocks.hasValue && !blocks.hasError) {
          return const Center(child: GoldLoader());
        }
        final list = [
          for (final m in history.messages)
            if (!m.hiddenFor(blocked)) m,
        ];
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _markRead(history);
          _maybeLoadMore();
        });
        if (list.isEmpty && !history.hasMore) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                c.description ?? 'Scrivi il primo messaggio!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: context.pal.textMuted),
              ),
            ),
          );
        }
        final byId = {for (final m in history.messages) m.id: m};
        // Il primo messaggio nuovo: il più vecchio tra quelli (di altri) arrivati dopo
        // l'ultima lettura. I messaggi sono dal più recente al più vecchio. Se l'ultima
        // lettura è prima di tutti quelli caricati il separatore aspetta le pagine
        // precedenti, altrimenti finirebbe nel posto sbagliato.
        int? firstNew;
        final readBefore = _readBefore;
        if (readBefore != null &&
            (!history.hasMore ||
                (history.messages.isNotEmpty &&
                    !history.messages.last.createdAt.isAfter(readBefore)))) {
          for (var i = 0; i < list.length; i++) {
            if (!list[i].createdAt.isAfter(readBefore)) break;
            if (list[i].authorId != me?.id && !list[i].isLocal) firstNew = i;
          }
        }
        String nameOf(String? id) =>
            members[id]?.displayName ?? (id == null ? 'MILANAC' : 'Ex membro');
        // Nelle citazioni i propri messaggi sono "Tu".
        String quotedName(String? id) =>
            id != null && id == me?.id ? 'Tu' : nameOf(id);
        final showTop =
            history.hasMore || history.loadingMore || history.loadMoreFailed;
        // Lista al contrario: il più recente in basso.
        return KeyedSubtree(
          key: const ValueKey('chat-messaggi'),
          child: ListView.builder(
            key: _listKey,
            controller: _scroll,
            reverse: true,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            itemCount: list.length + (showTop ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == list.length) {
                return _LoadMoreRow(
                  loading: history.loadingMore,
                  failed: history.loadMoreFailed,
                  onRetry: () => ref.read(provider.notifier).loadMore(),
                );
              }
              final m = list[i];
              final older = i + 1 < list.length ? list[i + 1] : null;
              final newDay =
                  older == null || !_sameDay(older.createdAt, m.createdAt);
              final sameAuthor =
                  !newDay &&
                  older.authorId == m.authorId &&
                  !older.isSystem &&
                  m.createdAt.difference(older.createdAt).inMinutes < 5;
              final mine = m.authorId == me?.id;
              final author = members[m.authorId];
              final replyTo = m.replyTo;
              final openPoll =
                  m.isPoll && !m.isLocal && !(ChatPoll.of(m)?.closed ?? true);
              final target = _target;
              final Widget row = m.isSystem
                  ? _SystemMessage(message: m)
                  : _Bubble(
                      message: m,
                      author: author,
                      authorName: nameOf(m.authorId),
                      mine: mine,
                      showAuthor: !sameAuthor,
                      myId: me?.id,
                      nameOf: quotedName,
                      onReact: m.isLocal || me == null
                          ? null
                          : (emoji) => _react(m, emoji),
                      quote: replyTo == null
                          ? null
                          : _Quote(
                              messageId: replyTo,
                              loaded: byId[replyTo],
                              deleted: history.deleted.contains(replyTo),
                              blocked: blocked,
                              nameOf: quotedName,
                              onTap: () => _goTo(replyTo),
                            ),
                      canDelete:
                          !m.isLocal && (mine || (me?.isDirettivo ?? false)),
                      onReply: canWrite ? () => _reply(m) : null,
                      onDelete: () => _confirmDelete(m),
                      // Di un altro, e con l'account: chi l'ha cancellato non si
                      // può né segnalare né bloccare.
                      onReport: mine || author == null
                          ? null
                          : () => showReport(
                              this.context,
                              memberId: author.id,
                              name: author.displayName,
                              message: m,
                            ),
                      onBlock: mine || author == null
                          ? null
                          : () => confirmBlock(
                              this.context,
                              memberId: author.id,
                              name: author.displayName,
                              message: m,
                            ),
                      onClosePoll:
                          openPoll && (mine || (me?.isDirettivo ?? false))
                          ? () => _closePoll(m)
                          : null,
                      onRetry: () => _retry(m),
                      onDiscard: () =>
                          ref.read(provider.notifier).discard(m.id),
                    );
              final swipe = canWrite && !m.isSystem && !m.isLocal
                  ? _SwipeToReply(onReply: () => _reply(m), child: row)
                  : row;
              return Column(
                children: [
                  if (newDay) _DaySeparator(m.createdAt),
                  if (i == firstNew) const _NewMessagesSeparator(),
                  target?.id == m.id
                      ? _Flash(key: target!.key, child: swipe)
                      : swipe,
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _composer() {
    final members = {
      for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
        m.id: m.displayName,
    };
    final canSend = _hasText || _image != null;
    final p = context.pal;
    OutlineInputBorder pill(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(22),
      borderSide: BorderSide(color: color, width: 1.5),
    );
    final pollButton = IconButton(
      tooltip: 'Crea un sondaggio',
      onPressed: _createPoll,
      icon: Icon(Icons.poll_rounded, size: 22, color: p.textSecondary),
    );
    // Barra di scrittura della tavola 13: foto, "Messaggio", microfono (tieni premuto) o
    // invio.
    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_replyTo != null)
            _ReplyStrip(
              message: _replyTo!,
              title: _replyTo!.authorId == ref.watch(currentUserIdProvider)
                  ? 'Rispondi al tuo messaggio'
                  : 'Rispondi a ${members[_replyTo!.authorId] ?? 'Ex membro'}',
              onClose: () => setState(() => _replyTo = null),
            ),
          if (_image != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 8, 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      // Anteprima alta 90: decodificata a quell'altezza.
                      child: Image.memory(
                        _image!,
                        height: 90,
                        cacheHeight:
                            (90 * MediaQuery.devicePixelRatioOf(context))
                                .round(),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: IconButton.filled(
                      tooltip: 'Togli la foto',
                      style: IconButton.styleFrom(
                        backgroundColor: p.surfaceHigher,
                        foregroundColor: p.text,
                        minimumSize: const Size(32, 32),
                        fixedSize: const Size(32, 32),
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: () => setState(() => _image = null),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!_recording) ...[
                IconButton(
                  tooltip: 'Aggiungi una foto',
                  onPressed: _pickImage,
                  icon: Icon(
                    Icons.image_rounded,
                    size: 22,
                    color: p.textSecondary,
                  ),
                ),
                // Mentre si scrive il sondaggio lascia il posto al testo.
                if (MediaQuery.disableAnimationsOf(context))
                  _hasText ? const SizedBox.shrink() : pollButton
                else
                  AnimatedSize(
                    duration: const Duration(milliseconds: 150),
                    alignment: Alignment.centerLeft,
                    child: _hasText ? const SizedBox(height: 48) : pollButton,
                  ),
              ],
              Expanded(
                child: _recording
                    ? _RecordingIndicator(
                        seconds: _recSeconds,
                        cancelling: _recCancel,
                      )
                    : Semantics(
                        label: 'Messaggio',
                        child: Focus(
                          // Con la tastiera del computer Invio manda il
                          // messaggio e Maiusc+Invio va a capo.
                          onKeyEvent: _enterSends,
                          child: TextField(
                            controller: _text,
                            focusNode: _inputFocus,
                            // Sui telefoni la tastiera riprende il posto delle emoji.
                            onTap: () {
                              if (_emojiOpen && !_onDesktop) {
                                widget.emojiOpen.value = false;
                              }
                            },
                            minLines: 1,
                            maxLines: 5,
                            maxLength: _maxMessageLength,
                            textCapitalization: TextCapitalization.sentences,
                            style: TextStyle(fontSize: 16, color: p.text),
                            decoration: InputDecoration(
                              // Sempre su una riga, più piccolo se non ci sta (320 px
                              // con il testo grande). Il lettore di schermo ha già il
                              // nome del campo: non lo ripete.
                              hint: ExcludeSemantics(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Messaggio',
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: p.textDisabled,
                                    ),
                                  ),
                                ),
                              ),
                              counterText: '',
                              isDense: true,
                              filled: true,
                              fillColor: p.surfaceHigh,
                              contentPadding: const EdgeInsets.fromLTRB(
                                0,
                                11,
                                14,
                                11,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              prefixIcon: IconButton(
                                tooltip: _emojiOpen
                                    ? 'Chiudi le emoji'
                                    : 'Emoji',
                                onPressed: _toggleEmoji,
                                icon: Icon(
                                  _emojiOpen && !_onDesktop
                                      ? Icons.keyboard_rounded
                                      : Icons.emoji_emotions_outlined,
                                  size: 22,
                                  color: _emojiOpen
                                      ? p.accentText
                                      : p.textSecondary,
                                ),
                              ),
                              border: pill(p.borderStrong),
                              enabledBorder: pill(p.borderStrong),
                              focusedBorder: pill(p.chipBorder),
                            ),
                            onSubmitted: (_) => _send(),
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 6),
              if (canSend && !_recording)
                _RoundAction(
                  tooltip: 'Invia',
                  icon: Icons.send_rounded,
                  onPressed: () => _send(),
                )
              else
                _MicButton(
                  recording: _recording,
                  onTap: _micTapped,
                  onStart: _startRecording,
                  onMove: (dx) {
                    final cancel = dx < -80;
                    if (cancel != _recCancel) {
                      setState(() => _recCancel = cancel);
                    }
                  },
                  onEnd: () {
                    _pressing = false;
                    _finishRecording(send: true);
                  },
                  onCancel: () {
                    _pressing = false;
                    _finishRecording(send: false);
                  },
                ),
            ],
          ),
          if (_emojiOpen && !_recording)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: EmojiPanel(
                height: math.min(264, MediaQuery.sizeOf(context).height * .38),
                onPick: _insertEmoji,
              ),
            ),
        ],
      ),
    );
    return WideBand(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: widget.embedded ? _Centered(child: bar) : bar,
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Il canale non c'è (eliminato, o riservato e non visibile a chi è entrato).
class _ChannelUnavailable extends StatelessWidget {
  const _ChannelUnavailable({required this.onExit});
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 40,
              color: p.textMuted,
            ),
            const SizedBox(height: 12),
            Text(
              'Canale non disponibile',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Non esiste più oppure non è tra quelli che puoi vedere.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: p.textSecondary),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onExit,
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Torna alla chat'),
            ),
          ],
        ),
      ),
    );
  }
}

/// In cima alla conversazione: i messaggi precedenti in arrivo, oppure "Riprova".
class _LoadMoreRow extends StatelessWidget {
  const _LoadMoreRow({
    required this.loading,
    required this.failed,
    required this.onRetry,
  });
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: Center(
      child: failed
          ? TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Messaggi precedenti non caricati · Riprova'),
            )
          : loading
          ? const SizedBox(width: 22, height: 22, child: GoldLoader(size: 22))
          : null,
    ),
  );
}

/// Pulsante tondo oro della barra di scrittura (invia).
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return IconButton.filled(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        minimumSize: const Size(48, 48),
        fixedSize: const Size(48, 48),
      ),
      icon: Icon(icon, size: 22),
    );
  }
}

/// Pulsante del microfono: tieni premuto per registrare, scorri a sinistra per annullare.
class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.recording,
    required this.onTap,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
    required this.onCancel,
  });
  final bool recording;
  final VoidCallback onTap;
  final VoidCallback onStart;
  final void Function(double dx) onMove;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      button: true,
      label: 'Tieni premuto per registrare un vocale',
      child: GestureDetector(
        onTap: onTap,
        onLongPressStart: (_) => onStart(),
        onLongPressMoveUpdate: (d) => onMove(d.offsetFromOrigin.dx),
        onLongPressEnd: (_) => onEnd(),
        onLongPressCancel: onCancel,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: recording ? 56 : 48,
          height: recording ? 56 : 48,
          decoration: BoxDecoration(
            color: p.accent,
            shape: BoxShape.circle,
            boxShadow: recording
                ? [
                    BoxShadow(
                      color: p.accent.withValues(alpha: .45),
                      blurRadius: 16,
                    ),
                  ]
                : null,
          ),
          child: Icon(
            Icons.mic_rounded,
            color: p.onAccent,
            size: recording ? 26 : 22,
          ),
        ),
      ),
    );
  }
}

/// Al posto del campo di testo mentre si registra: punto rosso, durata e istruzioni.
class _RecordingIndicator extends StatelessWidget {
  const _RecordingIndicator({required this.seconds, required this.cancelling});
  final int seconds;
  final bool cancelling;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 10),
          Icon(Icons.circle, size: 12, color: p.danger),
          const SizedBox(width: 8),
          Text(
            formatSeconds(seconds),
            style: TextStyle(
              fontFamily: sportFont,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: p.text,
            ),
          ),
          const SizedBox(width: 12),
          // Su schermi stretti (o con il testo grande) le istruzioni si accorciano.
          Expanded(
            child: Text(
              cancelling ? 'Rilascia per annullare' : '◀ Scorri per annullare',
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: cancelling ? p.danger : p.textMuted,
                fontSize: 14,
                fontWeight: cancelling ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}

/// Sopra il campo di testo: il messaggio a cui si sta rispondendo.
class _ReplyStrip extends StatelessWidget {
  const _ReplyStrip({
    required this.message,
    required this.title,
    required this.onClose,
  });
  final ChatMessage message;

  /// "Rispondi a Marco Rossi" (o "al tuo messaggio").
  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: p.accentText, width: 3)),
      ),
      child: Row(
        children: [
          Icon(Icons.reply_rounded, size: 18, color: p.accentText),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.accentText,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  message.summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.textSecondary, fontSize: 14),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Annulla risposta',
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, size: 18, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Canale in sola lettura (Comunicazioni): vi scrive solo il Direttivo.
class _ReadOnlyNote extends StatelessWidget {
  const _ReadOnlyNote({this.centered = false});

  /// Fascia larga quanto il riquadro, con il testo al centro (schermi larghi).
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final note = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Row(
        children: [
          Icon(Icons.campaign_rounded, color: p.accentText, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Qui scrive solo il Direttivo: avvisi ufficiali, formazioni ed eventi.',
              style: TextStyle(color: p.textSecondary, fontSize: 14),
            ),
          ),
        ],
      ),
    );
    return WideBand(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: centered ? _Centered(child: note) : note,
      ),
    );
  }
}

/// Tiene il contenuto di una fascia nella colonna dei messaggi, al centro del
/// riquadro della conversazione (schermi larghi).
class _Centered extends StatelessWidget {
  const _Centered({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: ChatDesktop.conversationWidth,
      ),
      child: child,
    ),
  );
}

/// Separatore per giorno: pillola al centro ("Oggi", "Ieri", "Lunedì 12 ottobre").
class _DaySeparator extends ConsumerWidget {
  const _DaySeparator(this.day);
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final now = ref.watch(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    final long = DateFormat(
      d.year == today.year ? 'EEEE d MMMM' : 'EEEE d MMMM y',
      'it',
    ).format(day);
    final label = d == today
        ? 'Oggi'
        : d == today.subtract(const Duration(days: 1))
        ? 'Ieri'
        : '${long[0].toUpperCase()}${long.substring(1)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: p.surfaceHigh,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// Separatore "Nuovi messaggi" sopra il primo messaggio non ancora letto.
class _NewMessagesSeparator extends StatelessWidget {
  const _NewMessagesSeparator();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget line() => Expanded(child: Container(height: 1, color: p.chipBorder));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          line(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'Nuovi messaggi',
              style: TextStyle(
                color: p.accentText,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          line(),
        ],
      ),
    );
  }
}

/// Messaggio automatico (formazione pubblicata, carte speciali, nuovo ingresso nel
/// club...): al centro; un tocco apre la pagina di cui parla.
class _SystemMessage extends StatelessWidget {
  const _SystemMessage({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final kind = SystemMessageKind.of(message.systemType);
    final gold = kind.gold;
    // Pagine dentro le schede, mentre la conversazione sta sopra: ci si va con go
    // (push farebbe una seconda copia delle schede).
    final route = kind.route?.call(message.meta);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: Center(
        child: Material(
          color: gold ? p.accentTint : p.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: gold ? p.accentTintBorder : p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: route == null ? null : () => context.go(route),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    kind.icon,
                    size: 18,
                    color: gold ? p.accentText : p.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      message.body ?? '',
                      style: TextStyle(fontSize: 14, color: p.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    DateFormat('HH:mm').format(message.createdAt),
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bolla di un messaggio (tavola 13): le mie a destra in oro tenue, quelle degli
/// altri a sinistra con foto e nome; dentro citazione, foto, vocale, testo e ora.
class _Bubble extends ConsumerWidget {
  const _Bubble({
    required this.message,
    required this.author,
    required this.authorName,
    required this.mine,
    required this.showAuthor,
    required this.canDelete,
    required this.onReply,
    required this.onDelete,
    required this.onRetry,
    required this.onDiscard,
    required this.nameOf,
    this.myId,
    this.onReact,
    this.onClosePoll,
    this.onReport,
    this.onBlock,
    this.quote,
  });
  final ChatMessage message;
  final Member? author;
  final String authorName;
  final bool mine;
  final bool showAuthor;
  final bool canDelete;

  /// null se nel canale non si può scrivere (Comunicazioni per chi non è del
  /// Direttivo): niente "Rispondi".
  final VoidCallback? onReply;
  final VoidCallback onDelete;

  /// Messaggio non partito: si riprova o si toglie.
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  /// Sondaggio aperto, di chi scrive (o per il Direttivo): "Chiudi il sondaggio".
  final VoidCallback? onClosePoll;

  /// Messaggio di un altro membro: si segnala al Direttivo e si può bloccare chi l'ha
  /// scritto.
  final VoidCallback? onReport;
  final VoidCallback? onBlock;

  /// Il messaggio citato (se risponde a un altro).
  final Widget? quote;

  /// Chi è collegato (per evidenziare la sua reazione) e i nomi di chi ha reagito.
  final String? myId;
  final String Function(String? id) nameOf;

  /// Reagisce con un'emoji (null: toglie la propria reazione); null se al messaggio
  /// non si può reagire (non ancora partito).
  final Future<void> Function(String? emoji)? onReact;

  Future<void> _actions(BuildContext context) async {
    final failed = message.failed;
    final reply = onReply;
    final react = onReact;
    final canReply = reply != null && !message.isLocal;
    final canCopy = message.hasText;
    final canRemove = failed || canDelete;
    final closePoll = onClosePoll;
    final report = onReport;
    final block = onBlock;
    if (!failed &&
        !canReply &&
        !canCopy &&
        !canRemove &&
        closePoll == null &&
        report == null &&
        react == null) {
      return;
    }
    final mineNow = message.reactions[myId];
    final action = await showModalBottomSheet<String>(
      context: context,
      // Alto quanto serve: con tutte le voci, su un telefono piccolo, il mezzo schermo di
      // serie non basta.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (react != null)
                _QuickReactions(
                  selected: mineNow,
                  onPick: (emoji) => Navigator.pop(c, 'react:$emoji'),
                  onMore: () => Navigator.pop(c, 'react-more'),
                ),
              if (failed)
                ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: const Text('Riprova'),
                  onTap: () => Navigator.pop(c, 'retry'),
                ),
              if (canReply)
                ListTile(
                  leading: const Icon(Icons.reply_rounded),
                  title: const Text('Rispondi'),
                  onTap: () => Navigator.pop(c, 'reply'),
                ),
              if (canCopy)
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('Copia testo'),
                  onTap: () => Navigator.pop(c, 'copy'),
                ),
              if (closePoll != null)
                ListTile(
                  leading: const Icon(Icons.lock_rounded),
                  title: const Text('Chiudi il sondaggio'),
                  onTap: () => Navigator.pop(c, 'close-poll'),
                ),
              if (report != null)
                ListTile(
                  leading: const Icon(Icons.flag_rounded),
                  title: const Text('Segnala'),
                  onTap: () => Navigator.pop(c, 'report'),
                ),
              if (block != null)
                ListTile(
                  leading: const Icon(Icons.block_rounded),
                  title: Text('Blocca $authorName'),
                  onTap: () => Navigator.pop(c, 'block'),
                ),
              if (canRemove)
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: c.pal.danger,
                  ),
                  title: Text(
                    'Elimina messaggio',
                    style: TextStyle(color: c.pal.danger),
                  ),
                  onTap: () => Navigator.pop(c, 'delete'),
                ),
            ],
          ),
        ),
      ),
    );
    switch (action) {
      case 'retry':
        onRetry();
      case 'reply':
        reply?.call();
      case 'copy':
        await Clipboard.setData(ClipboardData(text: message.body!));
      case 'close-poll':
        closePoll?.call();
      case 'report':
        report?.call();
      case 'block':
        block?.call();
      case 'delete':
        // Un messaggio non partito c'è solo qui: si toglie senza chiedere.
        failed ? onDiscard() : onDelete();
      case 'react-more':
        if (!context.mounted) return;
        final emoji = await showEmojiSheet(context, title: 'Reagisci');
        if (emoji != null) await react?.call(emoji);
      case final String a when a.startsWith('react:'):
        // La stessa di prima la toglie.
        final emoji = a.substring('react:'.length);
        await react?.call(emoji == mineNow ? null : emoji);
    }
  }

  /// Chi ha reagito e con che cosa; la propria reazione si toglie da qui.
  Future<void> _whoReacted(BuildContext context) async {
    final entries = message.reactions.entries.toList()
      ..sort((a, b) {
        if (a.key == myId) return -1;
        if (b.key == myId) return 1;
        return nameOf(a.key)
            .toLowerCase()
            .compareTo(nameOf(b.key).toLowerCase());
      });
    final remove = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(c).height * .6,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  entries.length == 1
                      ? '1 reazione'
                      : '${entries.length} reazioni',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: c.pal.text,
                  ),
                ),
              ),
              for (final e in entries)
                ListTile(
                  leading: Text(e.value, style: const TextStyle(fontSize: 24)),
                  title: Text(nameOf(e.key)),
                  subtitle: e.key == myId && onReact != null
                      ? const Text('Tocca per toglierla')
                      : null,
                  onTap: e.key == myId && onReact != null
                      ? () => Navigator.pop(c, true)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
    if (remove ?? false) await onReact?.call(null);
  }

  /// Ora (con l'orologio finché è in invio) oppure "Non inviato".
  Widget _status(AppPalette p) {
    if (message.failed) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, size: 14, color: p.danger),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'Non inviato · tocca per riprovare',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: p.danger,
              ),
            ),
          ),
        ],
      );
    }
    final color = mine ? p.textSecondary : p.textMuted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          DateFormat('HH:mm').format(message.createdAt),
          style: TextStyle(fontSize: 12, color: color),
        ),
        if (message.sending)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(
              Icons.schedule_rounded,
              size: 12,
              color: color,
              semanticLabel: 'in invio',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final who = author;
    // Chi ha la carta speciale della settimana ha l'anello colorato sulla foto.
    final special = who == null
        ? null
        : ref.watch(activeSpecialCardProvider(who.id));
    // Toccando la foto o il nome si apre la sua carta.
    final openCard = who == null ? null : () => openPlayerCard(context, who.id);
    final screen = math.min(
      MediaQuery.sizeOf(context).width,
      ContentWidth.maxWidth,
    );
    final poll = ChatPoll.of(message);
    final bigEmoji =
        poll == null && !message.hasImage && !message.hasAudio && quote == null
        ? emojiOnlyCount(message.body ?? '')
        : 0;
    final reactions = message.reactions;
    // Un sondaggio prende la bolla più larga, per le barre dei risultati.
    final maxWidth = screen * (poll != null ? .78 : (mine ? .70 : .67));
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: EdgeInsets.fromLTRB(12, mine ? 9 : 8, 12, mine ? 7 : 6),
      decoration: BoxDecoration(
        color: mine ? p.accentTint : p.surfaceHigh,
        border: Border.all(
          color: message.isAnnouncement
              ? p.importantBorder
              : mine
              ? p.accentTintBorder
              : p.border,
          width: message.isAnnouncement ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(mine ? 16 : 4),
          bottomRight: Radius.circular(mine ? 4 : 16),
        ),
      ),
      // La bolla si stringe sul contenuto più largo; citazione e avvisi la riempiono
      // e l'ora resta in fondo a destra.
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.isAnnouncement)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.campaign_rounded, size: 16, color: p.accentText),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'AVVISO DEL DIRETTIVO',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.accentText,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (showAuthor && !mine)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Il lettore di schermo ha già la foto, con lo stesso comando.
                excludeFromSemantics: true,
                onTap: openCard,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    authorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.accentText,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ?quote,
            if (message.isReplay)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _ReplayBubble(message: message),
              ),
            if (message.hasImage)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _ChatImage(message: message, width: maxWidth - 24),
              ),
            if (message.hasAudio && !message.isReplay)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _VoiceBubble(message: message),
              ),
            if (message.isExpired)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _ExpiredChip(message: message),
              ),
            if (poll != null)
              PollCard(
                key: ValueKey('sondaggio-${message.id}'),
                message: message,
                poll: poll,
                width: maxWidth - 24,
              )
            else if (message.hasText)
              LinkText(
                message.body!,
                // Solo emoji (fino a tre): più grandi, come nelle altre chat.
                style: TextStyle(
                  fontSize: const [16.0, 44.0, 38.0, 32.0][bigEmoji],
                  color: p.text,
                  height: bigEmoji == 0 ? 1.3 : 1.15,
                ),
                linkColor: p.accentText,
              ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: _status(p),
              ),
            ),
          ],
        ),
      ),
    );
    final Widget? face = mine || !showAuthor
        ? null
        : who == null
        ? CircleAvatar(
            radius: 16,
            backgroundColor: p.surfaceHigher,
            child: Icon(Icons.person_rounded, size: 18, color: p.textMuted),
          )
        : special == null
        ? MemberAvatar(member: who, radius: 16)
        : Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: special.kind.color, width: 2),
            ),
            child: MemberAvatar(member: who, radius: 12),
          );
    return Padding(
      padding: EdgeInsets.only(top: showAuthor ? 10 : 4),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine)
            Semantics(
              container: true,
              button: face != null && openCard != null,
              label: face == null ? null : 'Carta di $authorName',
              onTap: face == null ? null : openCard,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: face == null ? null : openCard,
                // L'area da toccare è più grande della foto.
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 16, 8, 0),
                  child: SizedBox(width: 32, child: face),
                ),
              ),
            ),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: message.failed ? onRetry : null,
                  onLongPress: () => _actions(context),
                  // Con il mouse: tasto destro.
                  onSecondaryTap: () => _actions(context),
                  child: bubble,
                ),
                if (reactions.isNotEmpty)
                  _Reactions(
                    reactions: reactions,
                    myId: myId,
                    nameOf: nameOf,
                    onReact: onReact,
                    onWho: () => _whoReacted(context),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Le reazioni rapide in cima alle azioni di un messaggio: un tocco reagisce (quella
/// già messa è evidenziata: toccarla la toglie), "+" apre tutte le emoji.
class _QuickReactions extends StatelessWidget {
  const _QuickReactions({
    required this.selected,
    required this.onPick,
    required this.onMore,
  });
  final String? selected;
  final ValueChanged<String> onPick;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget button({
      required Widget child,
      required String label,
      required VoidCallback onTap,
      bool on = false,
    }) => Semantics(
      button: true,
      selected: on,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? p.accentTint : null,
            border: on ? Border.all(color: p.accentTintBorder) : null,
          ),
          child: child,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final emoji in quickReactions)
              button(
                label: 'Reagisci con $emoji',
                on: emoji == selected,
                onTap: () => onPick(emoji),
                child: Text(emoji, style: const TextStyle(fontSize: 24)),
              ),
            button(
              label: 'Altre emoji',
              onTap: onMore,
              child: Icon(Icons.add_rounded, color: p.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Le reazioni sotto una bolla: un'etichetta per emoji con quante persone l'hanno
/// messa (la propria è evidenziata). Un tocco mette la stessa reazione o toglie la
/// propria; tenendo premuto si vede chi ha reagito.
class _Reactions extends StatelessWidget {
  const _Reactions({
    required this.reactions,
    required this.myId,
    required this.nameOf,
    required this.onReact,
    required this.onWho,
  });
  final Map<String, String> reactions;
  final String? myId;
  final String Function(String? id) nameOf;
  final Future<void> Function(String? emoji)? onReact;
  final VoidCallback onWho;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final byEmoji = <String, List<String>>{};
    for (final e in reactions.entries) {
      (byEmoji[e.value] ??= []).add(e.key);
    }
    // Le più messe per prime; a parità, sempre nello stesso ordine.
    final groups = byEmoji.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.length.compareTo(a.value.length);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    final mineEmoji = reactions[myId];
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final g in groups)
            Builder(
              builder: (context) {
                final on = g.key == mineEmoji;
                final react = onReact;
                final names = [for (final id in g.value) nameOf(id)]..sort();
                final onTap = react == null
                    ? onWho
                    : () => react(on ? null : g.key);
                return Semantics(
                  button: true,
                  selected: on,
                  label:
                      '${g.key}, ${g.value.length == 1 ? '1 reazione' : '${g.value.length} reazioni'}',
                  onTap: onTap,
                  onLongPress: onWho,
                  excludeSemantics: true,
                  child: Tooltip(
                    message: names.join(', '),
                    // Con il dito: tenendo premuto si apre l'elenco, non il fumetto.
                    triggerMode: TooltipTriggerMode.manual,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: onTap,
                      onLongPress: onWho,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: on ? p.accentTint : p.surfaceHigh,
                          border: Border.all(
                            color: on ? p.accentTintBorder : p.border,
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(g.key, style: const TextStyle(fontSize: 15)),
                            const SizedBox(width: 5),
                            Text(
                              '${g.value.length}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: on ? p.accentText : p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Il messaggio citato dentro una bolla: tra quelli caricati, altrimenti (se è più
/// vecchio) chiesto al server; se è stato eliminato, "Messaggio non più disponibile".
class _Quote extends ConsumerWidget {
  const _Quote({
    required this.messageId,
    required this.loaded,
    required this.deleted,
    required this.blocked,
    required this.nameOf,
    required this.onTap,
  });
  final String messageId;
  final ChatMessage? loaded;
  final bool deleted;

  /// Va al messaggio citato.
  final VoidCallback onTap;

  /// Le persone bloccate: quello che scrivono non si legge nemmeno citato da altri.
  final Set<String> blocked;
  final String Function(String? authorId) nameOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    var quoted = loaded;
    var text = 'Messaggio non più disponibile';
    if (quoted == null && !deleted) {
      final fetched = ref.watch(quotedMessageProvider(messageId));
      quoted = fetched.value;
      if (!fetched.hasValue) {
        text = fetched.hasError ? 'Citazione non caricata' : '…';
      }
    }
    if (quoted?.hiddenFor(blocked) ?? false) {
      quoted = null;
      text = 'Messaggio di una persona che hai bloccato';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        container: true,
        button: quoted != null,
        hint: quoted == null ? null : 'Vai al messaggio',
        child: Material(
          color: p.surfaceHigher,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            // Eliminato o di una persona bloccata: non c'è niente da vedere.
            onTap: quoted == null ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    quoted == null
                        ? 'Messaggio precedente'
                        : nameOf(quoted.authorId),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.text,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    quoted?.summary ?? text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Trascinando un messaggio verso destra si risponde, come nelle altre chat: segue il
/// dito e, quando basta, una vibrazione leggera dice che si può lasciare.
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({required this.onReply, required this.child});
  final VoidCallback onReply;
  final Widget child;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  static const _enough = 56.0;
  static const _most = 72.0;
  double _moved = 0;
  bool _dragging = false;

  /// La risposta al messaggio preso: se intanto ne arriva uno nuovo le righe della lista
  /// scorrono di un posto, e qui sotto ce n'è un altro.
  VoidCallback? _reply;

  void _move(DragUpdateDetails d) {
    final before = _moved;
    setState(() {
      _dragging = true;
      _moved = (_moved + d.delta.dx).clamp(0.0, _most);
    });
    if (before < _enough && _moved >= _enough) Haptics.tap();
  }

  void _release({bool reply = false}) {
    setState(() {
      _dragging = false;
      _moved = 0;
    });
    if (reply) _reply?.call();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    // Con il mouse c'è il menu del tasto destro; con il lettore di schermo quello della
    // pressione lunga.
    supportedDevices: const {PointerDeviceKind.touch},
    excludeFromSemantics: true,
    onHorizontalDragStart: (_) => _reply = widget.onReply,
    onHorizontalDragUpdate: _move,
    onHorizontalDragEnd: (_) => _release(reply: _moved >= _enough),
    onHorizontalDragCancel: _release,
    child: Stack(
      children: [
        if (_moved > 0)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Opacity(
                opacity: math.min(1, _moved / _enough),
                child: Icon(Icons.reply_rounded, color: context.pal.accentText),
              ),
            ),
          ),
        AnimatedContainer(
          duration: _dragging || MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(_moved, 0, 0),
          child: widget.child,
        ),
      ],
    ),
  );
}

/// Lampo d'oro sul messaggio a cui si è appena arrivati.
class _Flash extends StatelessWidget {
  const _Flash({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gold = context.pal.accent;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .28, end: 0),
      duration: const Duration(milliseconds: 1500),
      // Con il movimento ridotto non sfuma: resta un momento e poi sparisce.
      curve: MediaQuery.disableAnimationsOf(context)
          ? const Threshold(.9)
          : Curves.easeInCubic,
      builder: (_, alpha, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: gold.withValues(alpha: alpha),
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      ),
      child: child,
    );
  }
}

/// In cima alla conversazione mentre si caricano i messaggi precedenti per arrivare a
/// uno di loro.
class _SeekingNote extends StatelessWidget {
  const _SeekingNote();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: p.surfaceHigher,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 18, height: 18, child: GoldLoader(size: 18)),
            const SizedBox(width: 10),
            Text(
              'Cerco il messaggio…',
              style: TextStyle(fontSize: 14, color: p.text),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un messaggio troppo vecchio per arrivarci scorrendo: per intero, in un foglio.
class _WholeMessage extends ConsumerWidget {
  const _WholeMessage(this.message);
  final ChatMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserIdProvider);
    final members = {
      for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
        m.id: m,
    };
    String nameOf(String? id) =>
        id != null && id == me ? 'Tu' : members[id]?.displayName ?? 'Ex membro';
    void nothing() {}
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DaySeparator(message.createdAt),
            if (message.isSystem)
              _SystemMessage(message: message)
            else
              _Bubble(
                message: message,
                author: members[message.authorId],
                authorName: nameOf(message.authorId),
                mine: message.authorId == me,
                showAuthor: true,
                myId: me,
                nameOf: nameOf,
                // Qui si legge soltanto: per rispondere si torna alla conversazione.
                canDelete: false,
                onReply: null,
                onDelete: nothing,
                onRetry: nothing,
                onDiscard: nothing,
              ),
          ],
        ),
      ),
    );
  }
}

/// L'anteprima del replay letta da `meta.board` senza fidarsi: un valore malformato non
/// deve rompere (o bloccare, con coordinate enormi) la bolla per tutti.
BoardState _previewBoard(Object? raw) {
  if (raw is! Map) return const BoardState();
  try {
    final b = BoardState.fromJson(Map<String, dynamic>.from(raw));
    double fit(double v) => v.isFinite ? v.clamp(0.0, 1.0) : .5;
    final ball = b.ball;
    return BoardState(
      module: b.module,
      team: b.team,
      tokens: [for (final t in b.tokens.take(60)) t.moved(fit(t.x), fit(t.y))],
      arrows: [
        for (final a in b.arrows.take(60))
          BoardArrow(
            x1: fit(a.x1),
            y1: fit(a.y1),
            x2: fit(a.x2),
            y2: fit(a.y2),
            dashed: a.dashed,
          ),
      ],
      heat: [for (final h in b.heat.take(300)) HeatPoint(fit(h.x), fit(h.y))],
      ball: ball == null
          ? null
          : BoardBall(x: fit(ball.x), y: fit(ball.y), holder: ball.holder),
      lines: [
        // Le più recenti, come sulla lavagna.
        for (final l in b.lines.skip(
          math.max(0, b.lines.length - BoardState.maxBallLines),
        ))
          BallLine(
            kind: l.kind,
            n: l.n.clamp(0, 999),
            x1: fit(l.x1),
            y1: fit(l.y1),
            x2: fit(l.x2),
            y2: fit(l.y2),
            fromPlayer: l.fromPlayer,
            toPlayer: l.toPlayer,
          ),
      ],
      view: b.view,
      piece: b.piece,
    );
  } catch (_) {
    return const BoardState();
  }
}

/// Replay della lavagna: il campo con il pulsante Play (si riproduce nell'app).
class _ReplayBubble extends StatelessWidget {
  const _ReplayBubble({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final board = _previewBoard(message.meta['board']);
    final title = message.replayTitle ?? 'Schema';
    return SizedBox(
      width: 210,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.draw_rounded, size: 16, color: p.accentText),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'SCHEMA CON AUDIO',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.accentText,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Stack(
            alignment: Alignment.center,
            children: [
              BoardPreview(state: board),
              if (!message.isExpired)
                IconButton.filled(
                  tooltip: 'Riproduci il replay',
                  style: IconButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    padding: const EdgeInsets.all(12),
                  ),
                  onPressed: () =>
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => ReplayPage(message: message),
                        ),
                      ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 32),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: p.text,
            ),
          ),
          if (message.durationS != null && !message.isExpired)
            Text(
              '${formatSeconds(message.durationS!)} · scade dopo 3 giorni',
              style: TextStyle(color: p.textMuted, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

/// L'allegato è scaduto (foto e vocali dopo 60 giorni, schemi dopo 3).
class _ExpiredChip extends StatelessWidget {
  const _ExpiredChip({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    // Il file non c'è più: la durata, che resta, dice se era un vocale.
    final (icon, text) = message.isReplay
        ? (Icons.draw_rounded, 'Schema scaduto')
        : message.durationS != null
        ? (Icons.mic_off_rounded, 'Vocale scaduto')
        : (Icons.image_rounded, 'Foto scaduta');
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surfaceHigher,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: p.textMuted),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(fontSize: 14, color: p.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ascolta il vocale di [message], lo mette in pausa o lo riprende.
Future<void> _toggleVoice(
  BuildContext context,
  WidgetRef ref,
  ChatMessage message,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final player = ref.read(voicePlayerProvider.notifier);
  void notice(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));
  final path = message.audioPath;
  if (path == null && message.isLocal) {
    notice('Il vocale si ascolta appena è inviato.');
    return;
  }
  try {
    // Il link firmato serve solo per caricare il vocale, e resta in memoria: pausa e
    // ripresa di quello già nel lettore non lo chiedono (vanno anche senza rete).
    await player.toggle(message.id, () async {
      final url = path == null
          ? ''
          : await ref.read(chatAudioUrlProvider(path).future);
      if (url.isEmpty) {
        throw const AppError('Vocale non disponibile nella demo.');
      }
      return url;
    });
  } catch (e) {
    // Il lettore è tornato libero: toccando di nuovo si riprova.
    notice(friendlyError(e, action: 'Vocale non disponibile'));
  }
}

/// Messaggio vocale: ascolta/pausa, forma d'onda (oro fin dove si è ascoltato) e
/// durata.
class _VoiceBubble extends ConsumerWidget {
  const _VoiceBubble({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    // Solo la bolla del vocale caricato si ridisegna a ogni scatto della posizione.
    final state = ref.watch(
      voicePlayerProvider.select((s) => s.playingId == message.id ? s : null),
    );
    final playing = state?.playing ?? false;
    final loading = state?.loading ?? false;
    // Se il lettore non sa quanto dura (nel browser capita) vale quello che dice il
    // messaggio.
    final total = state?.duration ?? Duration(seconds: message.durationS ?? 0);
    final wave = CustomPaint(
      size: const Size(double.infinity, 28),
      painter: _Waveform(
        seed: message.id.codeUnits.fold(7, (h, c) => (h * 31 + c) % 2147483647),
        progress: state == null || total == Duration.zero
            ? 0
            : state.position.inMilliseconds / total.inMilliseconds,
        played: p.accentText,
        idle: p.isDark ? p.outline : p.textDisabled,
      ),
    );
    return SizedBox(
      width: 206,
      child: Row(
        children: [
          IconButton.filled(
            tooltip: loading
                ? 'Annulla il caricamento'
                : playing
                ? 'Metti in pausa'
                : 'Ascolta il vocale',
            style: IconButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
              minimumSize: const Size(40, 40),
              fixedSize: const Size(40, 40),
              padding: EdgeInsets.zero,
            ),
            onPressed: () => _toggleVoice(context, ref, message),
            icon: loading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: GoldLoader(size: 18, color: p.onAccent),
                  )
                : Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 22,
                  ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: state == null || loading
                ? ExcludeSemantics(child: wave)
                : _VoiceTrack(
                    position: state.position,
                    total: total,
                    wave: wave,
                  ),
          ),
          const SizedBox(width: 6),
          // Fermo, quanto dura; mentre si ascolta, la velocità. Lo spazio è lo stesso:
          // l'onda non cambia larghezza.
          SizedBox(
            width: 48,
            child: state == null || loading
                ? Text(
                    formatSeconds(message.durationS ?? total.inSeconds),
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 13, color: p.textMuted),
                  )
                : const _SpeedButton(),
          ),
        ],
      ),
    );
  }
}

/// Il vocale che si sta ascoltando: l'onda, che si tocca per saltare in un altro punto
/// (senza trascinare: il dito che scorre muove la conversazione), e sotto a che punto si è.
class _VoiceTrack extends ConsumerWidget {
  const _VoiceTrack({
    required this.position,
    required this.total,
    required this.wave,
  });
  final Duration position;
  final Duration total;
  final Widget wave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void seek(Duration to) => ref.read(voicePlayerProvider.notifier).seek(to);
    // Con il lettore di schermo si va avanti e indietro di cinque secondi.
    const step = Duration(seconds: 5);
    final ahead = position + step < total ? position + step : total;
    final back = position > step ? position - step : Duration.zero;
    String at(Duration d) => formatSeconds(d.inSeconds);
    return Semantics(
      container: true,
      slider: true,
      label: 'Punto del vocale',
      value: '${at(position)} di ${at(total)}',
      increasedValue: at(ahead),
      decreasedValue: at(back),
      onIncrease: () => seek(ahead),
      onDecrease: () => seek(back),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) =>
            seek(total * (d.localPosition.dx / context.size!.width)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            wave,
            Text(
              at(position),
              style: TextStyle(fontSize: 12, color: context.pal.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// "1x", "1,5x", "2x": un tocco passa alla velocità seguente.
class _SpeedButton extends ConsumerWidget {
  const _SpeedButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final label = formatSpeed(ref.watch(voiceSpeedProvider));
    return Semantics(
      container: true,
      button: true,
      label: 'Velocità $label',
      excludeSemantics: true,
      onTap: () => ref.read(voiceSpeedProvider.notifier).next(),
      child: TextButton(
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 28),
          backgroundColor: p.surfaceHigher,
          foregroundColor: p.text,
          side: BorderSide(color: p.borderStrong),
          shape: const StadiumBorder(),
        ),
        onPressed: () => ref.read(voiceSpeedProvider.notifier).next(),
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// Forma d'onda del vocale: barre di altezza fissa per messaggio (non c'è l'onda
/// vera), in oro fin dove si è ascoltato.
class _Waveform extends CustomPainter {
  const _Waveform({
    required this.seed,
    required this.progress,
    required this.played,
    required this.idle,
  });
  final int seed;
  final double progress;
  final Color played;
  final Color idle;

  @override
  void paint(Canvas canvas, Size size) {
    const bar = 3.0, gap = 3.0;
    final count = ((size.width + gap) / (bar + gap)).floor();
    final paint = Paint();
    var x = seed % 2147483647;
    if (x <= 0) x += 2147483646;
    for (var i = 0; i < count; i++) {
      x = (x * 48271) % 2147483647;
      final h = 8.0 + x % 19;
      paint.color = i < progress * count ? played : idle;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (bar + gap), (size.height - h) / 2, bar, h),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Waveform old) =>
      old.progress != progress ||
      old.seed != seed ||
      old.played != played ||
      old.idle != idle;
}

class _ChatImage extends ConsumerStatefulWidget {
  const _ChatImage({required this.message, required this.width});
  final ChatMessage message;

  /// Larghezza della foto nella bolla.
  final double width;

  @override
  ConsumerState<_ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends ConsumerState<_ChatImage> {
  /// Dopo un errore il link firmato si rinnova una volta da solo (di solito era
  /// scaduto); poi resta il segnaposto, che si tocca per riprovare.
  bool _renewed = false;

  void _renew(String path) {
    if (mounted) ref.invalidate(chatImageUrlProvider(path));
  }

  Widget _unavailable(String path) {
    if (!_renewed) {
      _renewed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _renew(path));
    }
    return _ImageUnavailable(onRetry: () => _renew(path));
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final local = message.localImage;
    // Nella bolla la foto si decodifica alla larghezza in cui si vede, non a quella
    // della foto intera: con tante foto la chat resta leggera anche sui telefoni
    // economici. A schermo intero (con lo zoom) arriva intera.
    final cacheWidth = math.max(
      1,
      (widget.width * MediaQuery.devicePixelRatioOf(context)).round(),
    );
    final Widget image;
    // null finché la foto non c'è: aperta allora resterebbe una pagina vuota.
    Widget? full;
    if (local != null) {
      image = Image.memory(local, fit: BoxFit.cover, cacheWidth: cacheWidth);
      full = Image.memory(local);
    } else {
      final path = message.imagePath!;
      final link = ref.watch(chatImageUrlProvider(path));
      final url = link.value;
      if (url != null && url.isNotEmpty) {
        image = Image.network(
          url,
          fit: BoxFit.cover,
          cacheWidth: cacheWidth,
          errorBuilder: (_, _, _) => _unavailable(path),
        );
        // Finché arriva quella intera (o se non arriva) si vede quella della bolla.
        full = Image.network(
          url,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : image,
          errorBuilder: (_, _, _) => image,
        );
      } else {
        image = link.hasError
            ? _unavailable(path)
            : const SizedBox(height: 160, child: Center(child: GoldLoader()));
      }
    }
    final photo = full;
    return Semantics(
      container: true,
      button: photo != null,
      label: photo == null ? null : 'Foto',
      hint: photo == null ? null : 'Apri a tutto schermo',
      child: GestureDetector(
        onTap: photo == null
            ? null
            : () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) => _PhotoPage(photo: photo),
                ),
              ),
        child: SizedBox(
          width: widget.width,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: image,
            ),
          ),
        ),
      ),
    );
  }
}

/// Una foto a tutto schermo, su fondo nero: si ingrandisce con due dita, con due tocchi
/// o con la rotella del mouse.
class _PhotoPage extends StatefulWidget {
  const _PhotoPage({required this.photo});
  final Widget photo;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  final _zoom = TransformationController();
  var _tapped = Offset.zero;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  /// Due tocchi: ingrandisce il punto toccato, o torna alla foto intera.
  void _toggleZoom() {
    const scale = 2.5;
    _zoom.value = _zoom.value.getMaxScaleOnAxis() > 1.01
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(
              -_tapped.dx * (scale - 1),
              -_tapped.dy * (scale - 1),
              0,
              1,
            )
            ..scaleByDouble(scale, scale, 1, 1));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MilanacColors.black,
    // La foto usa tutto lo schermo, anche dietro alla barra.
    extendBodyBehindAppBar: true,
    appBar: AppBar(
      forceMaterialTransparency: true,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      automaticallyImplyLeading: false,
      leading: Center(
        child: IconButton(
          tooltip: 'Chiudi la foto',
          style: IconButton.styleFrom(
            backgroundColor: MilanacColors.black.withValues(alpha: .6),
            foregroundColor: MilanacColors.ivory,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ),
    ),
    body: GestureDetector(
      onDoubleTapDown: (d) => _tapped = d.localPosition,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _zoom,
        maxScale: 5,
        // Grande quanto lo schermo: ingrandendo si usa tutto, non solo il riquadro
        // della foto.
        child: Center(child: widget.photo),
      ),
    ),
  );
}

/// Al posto di una foto che non si carica.
class _ImageUnavailable extends StatelessWidget {
  const _ImageUnavailable({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return GestureDetector(
      onTap: onRetry,
      child: Container(
        height: 120,
        color: p.surfaceHigher,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.broken_image_rounded, color: p.textMuted),
            const SizedBox(height: 6),
            Text(
              'Foto non disponibile · tocca per riprovare',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
