/// "Rosa per il gestionale": il file che il Direttivo scarica dall'app e mette sulla
/// chiavetta, dove un programma senza rete disegna le carte dei giocatori. Ci sono nome
/// sulla carta, ruolo, carta e foto; mai i dati personali.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:share_plus/share_plus.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/gold_loader.dart';
import '../../shared/member_photo.dart';
import '../carta/archetypes.dart';
import '../carta/fut_stats.dart';
import '../carte/special_cards_repository.dart';
import 'member.dart';
import 'rosa_repository.dart';

/// Chi finisce nel file: i membri attivi e già accettati nel club, per ruolo (nell'ordine
/// di [fieldPositions], senza ruolo in fondo) e poi per nome.
List<Member> _squadMembers(Iterable<Member> rosa) {
  int position(Member m) {
    final i = fieldPositions.indexOf(m.fieldPosition ?? '');
    return i < 0 ? fieldPositions.length : i;
  }

  return rosa.where((m) => m.active && m.role != ClubRole.pending).toList()
    ..sort((a, b) {
      final byPosition = position(a).compareTo(position(b));
      if (byPosition != 0) return byPosition;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
}

/// Il tipo di un'immagine letto dai suoi primi byte, non dal nome del file. null se non è
/// PNG, JPEG o WebP.
String? imageMime(Uint8List bytes) {
  final head = latin1.decode(bytes.take(12).toList());
  if (head.startsWith('\x89PNG')) return 'image/png';
  if (head.startsWith('\xFF\xD8\xFF')) return 'image/jpeg';
  if (head.startsWith('RIFF') && head.endsWith('WEBP')) return 'image/webp';
  return null;
}

/// I percorsi delle foto di un membro, dalla preferita: senza sfondo, poi intera (come
/// sulla carta).
Iterable<String> _photoPaths(Member m) =>
    [m.avatarCutoutPath, m.avatarPath].nonNulls;

/// La foto da mettere nel file, tra quelle arrivate: la prima che è davvero un'immagine.
String? _photoPath(Member m, Map<String, Uint8List> photos) =>
    _photoPaths(m)
        .where((path) => imageMime(photos[path] ?? Uint8List(0)) != null)
        .firstOrNull;

/// I primi 8 caratteri di [id], o qualcuno in più se un altro di [all] comincia uguale.
String _shortId(String id, Iterable<String> all) {
  var length = 8;
  while (length < id.length &&
      all.any((o) => o != id && o.startsWith(id.substring(0, length)))) {
    length++;
  }
  return id.length > length ? id.substring(0, length) : id;
}

/// Il testo del file: la rosa ([rosa] intera, chi non ci va si scarta qui), con le carte
/// speciali valide adesso ([specials], per id del membro) e le foto arrivate ([photos],
/// per percorso).
///
/// Overall e statistiche sono quelli base: il bonus della carta speciale è a parte.
String squadJson({
  required Iterable<Member> rosa,
  required Map<String, SpecialCard> specials,
  required Map<String, Uint8List> photos,
  required DateTime now,
}) {
  final members = _squadMembers(rosa);
  final ids = [for (final m in members) m.id];
  final text = jsonEncode({
    'tipo': 'milanac-rosa',
    'versione': 1,
    // Ora italiana, senza fuso.
    'creata': italianClock(now).toIso8601String().substring(0, 19),
    'giocatori': [
      for (final m in members)
        _player(m, _shortId(m.id, ids), specials[m.id], photos),
    ],
  });
  // Il programma incolla questo testo nel commento di una funzione JavaScript: un "*/" in
  // un nome lo chiuderebbe. Per il JSON \u002a è lo stesso asterisco, e fuori dalle
  // stringhe non ce ne sono mai.
  return text.replaceAll('*', r'\u002a');
}

Map<String, Object?> _player(
  Member m,
  String id,
  SpecialCard? special,
  Map<String, Uint8List> photos,
) {
  final path = _photoPath(m, photos);
  final photo = photos[path];
  return {
    'id': id,
    'nome': m.displayName,
    'gamertag': m.gamertag,
    'ruolo': m.fieldPosition,
    'numero': m.shirtNumber,
    'squadre': teamsToJson(m.teams),
    'overall': m.overall,
    'speciale': special?.kind.name,
    'bonus': special?.bonus ?? 0,
    'statistiche': {
      for (final s in FutStat.forPosition(m.fieldPosition))
        s.short: ?m.futStats[s],
    },
    'nazionalita': m.nationality,
    // Lo stile scritto a mano resta com'è, come sulla carta.
    'archetipo': archetypeOf(m.playStyle)?.name ?? m.playStyle,
    'playstyle': [
      for (final c in chosenPlayStyles(m.playStyles))
        c.plus ? '${c.style.name}+' : c.style.name,
    ],
    'foto': photo == null
        ? null
        : 'data:${imageMime(photo)};base64,${base64Encode(photo)}',
    'ritaglio': photo != null && path == m.avatarCutoutPath,
  };
}

/// "Rosa MILANAC 2026-12-29.json", con il giorno in Italia: il programma sul PC cerca nei
/// Download proprio `Rosa MILANAC*.json`.
String squadFileName(DateTime now) {
  final day = italianDay(now).toIso8601String().substring(0, 10);
  return 'Rosa MILANAC $day.json';
}

/// Il file pronto da consegnare, con quanti giocatori ci sono e a quanti manca la foto
/// perché non si è scaricata.
typedef SquadFile = ({
  Uint8List bytes,
  String name,
  int players,
  int missingPhotos,
});

/// Prende rosa, carte speciali e foto e prepara il file.
Future<SquadFile> buildSquadFile(ProviderContainer container) async {
  // Seguite fino alla fine: una carta data mentre si scaricano le foto è già nel file.
  final specials = container.listen(activeSpecialCardsProvider, (_, _) {});
  try {
    final rosa = await _valueOf(container, rosaProvider);
    // Finché non arrivano, l'elenco di quelle attive è vuoto: sembrerebbero tutte carte
    // normali.
    await _valueOf(container, specialCardsProvider);
    final members = _squadMembers(rosa);
    final photos = await _photosOf(container, members);
    final now = container.read(clockProvider)();
    final json = squadJson(
      rosa: rosa,
      specials: specials.read(),
      photos: photos,
      now: now,
    );
    return (
      bytes: utf8.encode(json),
      name: squadFileName(now),
      players: members.length,
      missingPhotos: members
          .where(
            (m) => _photoPaths(m).isNotEmpty && _photoPath(m, photos) == null,
          )
          .length,
    );
  } finally {
    specials.close();
  }
}

/// Le foto dei membri (percorso → byte), quattro alla volta. Una che non arriva non ferma
/// le altre; se manca quella senza sfondo si prova con la intera.
Future<Map<String, Uint8List>> _photosOf(
  ProviderContainer container,
  List<Member> members,
) async {
  final photos = <String, Uint8List>{};
  final queue = Queue.of(members);
  Future<void> work() async {
    while (queue.isNotEmpty) {
      final member = queue.removeFirst();
      for (final path in _photoPaths(member)) {
        try {
          final bytes = await _valueOf(container, photoBytesProvider(path));
          if (bytes != null) photos[path] = bytes;
        } catch (_) {}
        if (_photoPath(member, photos) != null) break;
      }
    }
  }

  await Future.wait([for (var i = 0; i < 4; i++) work()]);
  return photos;
}

/// Il valore di [provider] appena c'è, tenendolo vivo intanto; se non va, il suo errore.
///
/// Non `provider.future`: con i nuovi tentativi senza fine dell'app (`retryForever`), dopo
/// un errore quello resta in attesa finché la rete non torna. Se il provider era già in
/// errore (l'avatar di una riga in vista) si riprova subito, senza aspettare il suo turno.
Future<T> _valueOf<T>(
  ProviderContainer container,
  ProviderBase<AsyncValue<T>> provider,
) async {
  final result = Completer<T>();
  StackTrace? before;
  void check(AsyncValue<T> value) {
    if (result.isCompleted) return;
    if (value.hasValue) {
      result.complete(value.requireValue);
    } else if (value.hasError && !identical(value.stackTrace, before)) {
      result.completeError(value.error!, value.stackTrace);
    }
  }

  final subscription = container.listen(provider, (_, value) => check(value));
  final current = subscription.read();
  if (current.hasError && !current.hasValue) {
    before = current.stackTrace;
    container.invalidate(provider);
  } else {
    check(current);
  }
  try {
    return await result.future.timeout(const Duration(seconds: 20));
  } finally {
    subscription.close();
  }
}

/// Consegna il file: dal browser va nei Download, sul telefono si apre il foglio di
/// condivisione. false se il foglio si chiude senza scegliere niente.
Future<bool> deliverSquadFile(SquadFile file) async {
  const type = 'application/json';
  if (kIsWeb) {
    // Non share_plus: sul PC proverebbe prima il pannello di Windows. Il nome del file è
    // quello dato a XFile: nel browser saveTo ignora il percorso.
    await XFile.fromData(
      file.bytes,
      mimeType: type,
      name: file.name,
    ).saveTo(file.name);
    return true;
  }
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(file.bytes, mimeType: type)],
      // Sul telefono il nome dato a XFile si perde.
      fileNameOverrides: [file.name],
    ),
  );
  return result.status != ShareResultStatus.dismissed;
}

/// Il menu "Altre azioni" di Rosa e squadre, solo per il Direttivo: scarica la rosa per il
/// gestionale. Mentre la prepara, al suo posto gira il caricamento.
class SquadExportMenu extends ConsumerStatefulWidget {
  const SquadExportMenu({super.key});

  @override
  ConsumerState<SquadExportMenu> createState() => _SquadExportMenuState();
}

class _SquadExportMenuState extends ConsumerState<SquadExportMenu> {
  var _working = false;

  Future<void> _download() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    setState(() => _working = true);
    try {
      final file = await buildSquadFile(container);
      // Pagina chiusa nel frattempo: sul telefono niente foglio di condivisione sopra
      // un'altra pagina. Dal browser il file arriva lo stesso.
      if (!mounted && !kIsWeb) return;
      if (await deliverSquadFile(file)) say(_notice(file));
    } catch (e) {
      say(friendlyError(e, action: 'Rosa non scaricata'));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// "Rosa scaricata: 24 giocatori. Mancano 2 foto: riprova tra poco."
  static String _notice(SquadFile file) => [
    kIsWeb ? 'Rosa scaricata:' : 'Rosa condivisa:',
    file.players == 1 ? '1 giocatore.' : '${file.players} giocatori.',
    if (file.missingPhotos == 1) 'Manca 1 foto: riprova tra poco.',
    if (file.missingPhotos > 1)
      'Mancano ${file.missingPhotos} foto: riprova tra poco.',
  ].join(' ');

  @override
  Widget build(BuildContext context) {
    if (!(ref.watch(profileProvider).value?.isDirettivo ?? false)) {
      return const SizedBox.shrink();
    }
    if (_working) {
      return const Tooltip(
        message: 'Preparo la rosa',
        child: SizedBox.square(
          dimension: 48,
          // La barra in alto è scura in tutti e due i temi.
          child: Center(
            child: GoldLoader(size: 22, color: MilanacColors.goldLight),
          ),
        ),
      );
    }
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Altre azioni',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _download,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Scarica la rosa per il gestionale'),
              const SizedBox(height: 2),
              Text(
                'Nomi, ruoli, carte e foto per il programma sulla chiavetta',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: context.pal.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
