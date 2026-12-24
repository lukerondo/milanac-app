import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Sui telefoni l'app resta in verticale: sdraiata, tra le barre e la tastiera non resta
/// spazio per le pagine e la lavagna diventa un francobollo. Tablet e PC girano liberi.
///
/// Sta nel `builder` di `MaterialApp` e non in `main()`: prima del primo disegno la misura
/// dello schermo può essere zero, e si bloccherebbero anche i tablet.
class PortraitOnPhones extends StatefulWidget {
  const PortraitOnPhones({super.key, required this.child});
  final Widget child;

  /// Lato corto da cui uno schermo è quello di un tablet (la soglia di Android).
  static const tabletSide = 600.0;

  @override
  State<PortraitOnPhones> createState() => _PortraitOnPhonesState();
}

class _PortraitOnPhonesState extends State<PortraitOnPhones> {
  bool _phone = false;

  /// Pagine aperte che si possono guardare anche di lato ([RotatesOnPhones]).
  int _free = 0;
  bool _locked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final side = MediaQuery.sizeOf(context).shortestSide;
    if (side == 0) return;
    _phone = side < PortraitOnPhones.tabletSide;
    _update();
  }

  void _update() {
    final lock = _phone && _free == 0;
    // Nel browser decide la finestra.
    if (kIsWeb || lock == _locked) return;
    _locked = lock;
    SystemChrome.setPreferredOrientations(
      // Lista vuota: come vuole il telefono.
      lock ? const [DeviceOrientation.portraitUp] : const [],
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Per le pagine con una foto o un video a tutto schermo: finché sono aperte anche il
/// telefono si può girare. Comunque si chiudano, anche con un gesto, si torna in verticale.
mixin RotatesOnPhones<T extends StatefulWidget> on State<T> {
  _PortraitOnPhonesState? _lock;

  @override
  void initState() {
    super.initState();
    _lock = context.findAncestorStateOfType<_PortraitOnPhonesState>()
      ?.._free += 1
      .._update();
  }

  @override
  void dispose() {
    _lock
      ?.._free -= 1
      .._update();
    super.dispose();
  }
}
