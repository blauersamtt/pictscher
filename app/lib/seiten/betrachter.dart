// Grosser Betrachter: wischen, zoomen, Videos abspielen, Favorit setzen.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../api.dart';
import '../modelle.dart';
import '../ui.dart';

class Betrachter extends StatefulWidget {
  const Betrachter({super.key, required this.medien, required this.start, this.nachladen});

  /// Dieselbe Liste wie in der Ansicht dahinter: wächst mit, wenn [nachladen] mehr holt.
  final List<Medium> medien;
  final int start;
  final Future<void> Function()? nachladen;

  @override
  State<Betrachter> createState() => _BetrachterState();
}

class _BetrachterState extends State<Betrachter> {
  late final PageController _seiten = PageController(initialPage: widget.start);
  late int _index = widget.start;
  bool _leisten = true;
  bool _gezoomt = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _seiten.dispose();
    super.dispose();
  }

  Medium get _aktuell => widget.medien[_index];

  Future<void> _favorit() async {
    final m = _aktuell;
    final neu = !m.favorit;
    setState(() => m.favorit = neu);
    try {
      await apiVon(context).favoritSetzen(m.id, neu);
    } on ApiFehler catch (f) {
      setState(() => m.favorit = !neu);
      if (mounted) melden(context, f.meldung);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = _aktuell;
    return Theme(
      data: ThemeData.dark(),
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBodyBehindAppBar: true,
        appBar: _leisten
            ? AppBar(
                backgroundColor: Colors.black45,
                foregroundColor: Colors.white,
                title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m.aufgenommen == null ? m.dateiname : datumText(m.aufgenommen!),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  Text(
                    m.aufgenommen == null
                        ? '${_index + 1} von ${widget.medien.length}'
                        : '${m.aufgenommen!.hour.toString().padLeft(2, '0')}:${m.aufgenommen!.minute.toString().padLeft(2, '0')} · ${m.dateiname}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ]),
                actions: [
                  IconButton(
                    tooltip: m.favorit ? 'Kein Favorit mehr' : 'Favorit',
                    icon: Icon(m.favorit ? Icons.favorite : Icons.favorite_border),
                    onPressed: _favorit,
                  ),
                ],
              )
            : null,
        body: PageView.builder(
          controller: _seiten,
          physics: _gezoomt ? const NeverScrollableScrollPhysics() : null,
          itemCount: widget.medien.length,
          onPageChanged: (i) {
            setState(() {
              _index = i;
              _gezoomt = false;
            });
            if (i > widget.medien.length - 10) widget.nachladen?.call().then((_) => mounted ? setState(() {}) : null);
          },
          itemBuilder: (context, i) {
            final x = widget.medien[i];
            return GestureDetector(
              onTap: () => setState(() => _leisten = !_leisten),
              child: x.istVideo
                  ? _Video(medium: x, aktiv: i == _index)
                  : _Foto(medium: x, gezoomt: (z) => setState(() => _gezoomt = z)),
            );
          },
        ),
      ),
    );
  }
}

class _Foto extends StatefulWidget {
  const _Foto({required this.medium, required this.gezoomt});
  final Medium medium;
  final ValueChanged<bool> gezoomt;

  @override
  State<_Foto> createState() => _FotoState();
}

class _FotoState extends State<_Foto> {
  final _zoom = TransformationController();

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: () {
        final gross = _zoom.value.getMaxScaleOnAxis() > 1.01;
        _zoom.value = gross ? Matrix4.identity() : (Matrix4.identity()..scaleByDouble(2.5, 2.5, 1, 1));
        widget.gezoomt(!gross);
      },
      child: InteractiveViewer(
        transformationController: _zoom,
        maxScale: 6,
        onInteractionEnd: (_) => widget.gezoomt(_zoom.value.getMaxScaleOnAxis() > 1.01),
        child: SizedBox.expand(
          child: Stack(fit: StackFit.expand, children: [
            // Erst das kleine Bild (meist schon im Zwischenspeicher), darüber das grosse
            ServerBild(id: widget.medium.id, fit: BoxFit.contain),
            ServerBild(id: widget.medium.id, gross: true, fit: BoxFit.contain),
          ]),
        ),
      ),
    );
  }
}

class _Video extends StatefulWidget {
  const _Video({required this.medium, required this.aktiv});
  final Medium medium;
  final bool aktiv;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> {
  VideoPlayerController? _spieler;
  String? _fehler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_spieler == null) {
      final api = apiVon(context);
      _spieler = VideoPlayerController.networkUrl(Uri.parse(api.videoUrl(widget.medium.id)), httpHeaders: api.kopf)
        ..initialize().then((_) {
          if (!mounted) return;
          setState(() {});
          if (widget.aktiv) _spieler!.play();
        }).catchError((Object _) {
          if (mounted) setState(() => _fehler = 'Dieses Video lässt sich hier nicht abspielen.');
        })
        ..addListener(() {
          if (mounted) setState(() {});
        });
    }
  }

  @override
  void didUpdateWidget(_Video alt) {
    super.didUpdateWidget(alt);
    if (!widget.aktiv) _spieler?.pause();
  }

  @override
  void dispose() {
    _spieler?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _spieler;
    if (_fehler != null) {
      return Center(child: Text(_fehler!, style: const TextStyle(color: Colors.white70)));
    }
    if (s == null || !s.value.isInitialized) {
      return Stack(fit: StackFit.expand, children: [
        ServerBild(id: widget.medium.id, gross: true, fit: BoxFit.contain),
        const Center(child: CircularProgressIndicator()),
      ]);
    }
    return Stack(children: [
      Center(child: AspectRatio(aspectRatio: s.value.aspectRatio, child: VideoPlayer(s))),
      Positioned.fill(
        child: Center(
          child: IconButton.filledTonal(
            iconSize: 40,
            icon: Icon(s.value.isPlaying ? Icons.pause : Icons.play_arrow),
            onPressed: () async {
              if (s.value.isPlaying) return s.pause();
              // Am Ende: von vorne beginnen statt stumm stehen zu bleiben.
              if (s.value.position >= s.value.duration) await s.seekTo(Duration.zero);
              await s.play();
            },
          ),
        ),
      ),
      Positioned(
        left: 16,
        right: 16,
        bottom: 32,
        child: SafeArea(
          child: Row(children: [
            Text(dauerText(s.value.position.inMilliseconds), style: const TextStyle(color: Colors.white)),
            const SizedBox(width: 12),
            Expanded(child: VideoProgressIndicator(s, allowScrubbing: true, padding: const EdgeInsets.symmetric(vertical: 12))),
            const SizedBox(width: 12),
            Text(dauerText(s.value.duration.inMilliseconds), style: const TextStyle(color: Colors.white)),
          ]),
        ),
      ),
    ]);
  }
}
