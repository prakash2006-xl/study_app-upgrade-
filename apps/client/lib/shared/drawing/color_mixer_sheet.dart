import 'package:flutter/material.dart';
import 'study_brush.dart';

/// Opens a full interactive color mixer & curated palette sheet and returns
/// the chosen [Color] (with alpha), or `null` if cancelled.
Future<Color?> showColorMixerDialog({
  required BuildContext context,
  required Color initialColor,
  List<Color> customSwatches = const [],
  ValueChanged<Color>? onSaveCustomSwatch,
}) {
  return showDialog<Color>(
    context: context,
    builder: (ctx) => _ColorMixerDialog(
      initialColor: initialColor,
      customSwatches: customSwatches,
      onSaveCustomSwatch: onSaveCustomSwatch,
    ),
  );
}

class _ColorMixerDialog extends StatefulWidget {
  final Color initialColor;
  final List<Color> customSwatches;
  final ValueChanged<Color>? onSaveCustomSwatch;

  const _ColorMixerDialog({
    required this.initialColor,
    required this.customSwatches,
    this.onSaveCustomSwatch,
  });

  @override
  State<_ColorMixerDialog> createState() => _ColorMixerDialogState();
}

class _ColorMixerDialogState extends State<_ColorMixerDialog> {
  late HSVColor _hsv;
  late double _alpha;
  late TextEditingController _hexCtrl;

  // Two-color Paint Mixer lab
  Color _mixA = const Color(0xFF3B82F6);
  Color _mixB = const Color(0xFFEC4899);
  double _mixRatio = 0.5;
  bool _pickingMixTargetA = true;

  @override
  void initState() {
    super.initState();
    _alpha = widget.initialColor.a.clamp(0.05, 1.0);
    _hsv = HSVColor.fromColor(widget.initialColor.withValues(alpha: 1.0));
    _hexCtrl = TextEditingController(text: _toHex(_currentColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  Color get _currentColor => _hsv.toColor().withValues(alpha: _alpha);

  String _toHex(Color c) {
    final r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
    return '#${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
  }

  void _setColor(Color c, {bool updateAlpha = false}) {
    setState(() {
      if (updateAlpha) _alpha = c.a.clamp(0.05, 1.0);
      _hsv = HSVColor.fromColor(c.withValues(alpha: 1.0));
      _hexCtrl.text = _toHex(_currentColor);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _currentColor;
    final r = (c.r * 255).round();
    final g = (c.g * 255).round();
    final b = (c.b * 255).round();
    final mixed = mixColors(_mixA, _mixB, _mixRatio).withValues(alpha: _alpha);

    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white54, width: 1.5),
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(child: Text('Color Palette & Mixer')),
        ],
      ),
      content: DefaultTabController(
        length: 3,
        child: SizedBox(
          width: 440,
          height: 430,
          child: Column(
            children: [
              const TabBar(
                tabs: [
                  Tab(text: 'Palettes'),
                  Tab(text: 'Spectrum / RGB'),
                  Tab(text: 'Color Mixer'),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TabBarView(
                  children: [
                    // Tab 1: Curated Palettes + Custom Swatches
                    SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.customSwatches.isNotEmpty) ...[
                            const Text('Custom Mixes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: widget.customSwatches.map(_swatchChip).toList(),
                            ),
                            const SizedBox(height: 14),
                          ],
                          for (final entry in kCuratedColorPalettes.entries) ...[
                            Text(entry.key, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: entry.value.map(_swatchChip).toList(),
                            ),
                            const SizedBox(height: 14),
                          ],
                        ],
                      ),
                    ),

                    // Tab 2: HSV Spectrum + RGB + Hex
                    SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 2D Saturation/Value box
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final width = constraints.maxWidth;
                              const height = 140.0;
                              return GestureDetector(
                                onPanDown: (d) => _updateSv(d.localPosition, width, height),
                                onPanUpdate: (d) => _updateSv(d.localPosition, width, height),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: width,
                                    height: height,
                                    child: Stack(
                                      children: [
                                        Container(color: HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor()),
                                        Container(
                                          decoration: const BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [Colors.white, Colors.transparent],
                                            ),
                                          ),
                                        ),
                                        Container(
                                          decoration: const BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [Colors.transparent, Colors.black],
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          left: (_hsv.saturation * width - 8).clamp(0.0, width - 16),
                                          top: ((1 - _hsv.value) * height - 8).clamp(0.0, height - 16),
                                          child: Container(
                                            width: 16,
                                            height: 16,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 2.5),
                                              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          _sliderRow('Hue', _hsv.hue, 0, 360, (v) {
                            setState(() {
                              _hsv = _hsv.withHue(v);
                              _hexCtrl.text = _toHex(_currentColor);
                            });
                          }),
                          _sliderRow('Red ($r)', r.toDouble(), 0, 255, (v) {
                            _setColor(Color.fromARGB(255, v.round(), g, b));
                          }, activeColor: Colors.redAccent),
                          _sliderRow('Green ($g)', g.toDouble(), 0, 255, (v) {
                            _setColor(Color.fromARGB(255, r, v.round(), b));
                          }, activeColor: Colors.greenAccent),
                          _sliderRow('Blue ($b)', b.toDouble(), 0, 255, (v) {
                            _setColor(Color.fromARGB(255, r, g, v.round()));
                          }, activeColor: Colors.blueAccent),
                          _sliderRow('Alpha (${(_alpha * 100).round()}%)', _alpha, 0.05, 1.0, (v) {
                            setState(() => _alpha = v);
                          }),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _hexCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Hex (#RRGGBB)',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                  onSubmitted: (val) {
                                    final clean = val.trim().replaceFirst('#', '');
                                    if (clean.length == 6) {
                                      final parsed = int.tryParse(clean, radix: 16);
                                      if (parsed != null) {
                                        _setColor(Color(0xFF000000 | parsed));
                                      }
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () => widget.onSaveCustomSwatch?.call(_currentColor),
                                child: const Text('Save Swatch'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Tab 3: Two-Color Paint Mixer
                    SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Blend any two base colors to mix custom ink or watercolor shades:',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _pickingMixTargetA = true),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: _pickingMixTargetA
                                            ? Theme.of(context).colorScheme.primary
                                            : Colors.white24,
                                        width: 2,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        CircleAvatar(backgroundColor: _mixA, radius: 14),
                                        const SizedBox(width: 8),
                                        const Text('Color A'),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8),
                                child: Icon(Icons.add),
                              ),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _pickingMixTargetA = false),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: !_pickingMixTargetA
                                            ? Theme.of(context).colorScheme.primary
                                            : Colors.white24,
                                        width: 2,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        CircleAvatar(backgroundColor: _mixB, radius: 14),
                                        const SizedBox(width: 8),
                                        const Text('Color B'),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text('Tap a color below to assign to the selected slot:', style: TextStyle(fontSize: 12, color: Colors.grey)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ...kCuratedColorPalettes['Classics & Ink']!,
                              ...kCuratedColorPalettes['Pastels']!.take(5),
                            ].map((swatch) {
                              return GestureDetector(
                                onTap: () {
                                  setState(() {
                                    if (_pickingMixTargetA) {
                                      _mixA = swatch;
                                    } else {
                                      _mixB = swatch;
                                    }
                                    _hsv = HSVColor.fromColor(mixColors(_mixA, _mixB, _mixRatio).withValues(alpha: 1.0));
                                    _hexCtrl.text = _toHex(_currentColor);
                                  });
                                },
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: swatch,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white24),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          _sliderRow(
                            'Mix (${(_mixRatio * 100).round()}% B)',
                            _mixRatio,
                            0.0,
                            1.0,
                            (v) {
                              setState(() {
                                _mixRatio = v;
                                _hsv = HSVColor.fromColor(mixColors(_mixA, _mixB, _mixRatio).withValues(alpha: 1.0));
                                _hexCtrl.text = _toHex(_currentColor);
                              });
                            },
                          ),
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              gradient: LinearGradient(colors: [_mixA, mixed, _mixB]),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Mixed: ${_toHex(mixed)}',
                                    style: const TextStyle(color: Colors.white, fontSize: 12),
                                  ),
                                ),
                                FilledButton.tonal(
                                  onPressed: () {
                                    _setColor(mixed);
                                    widget.onSaveCustomSwatch?.call(mixed);
                                  },
                                  child: const Text('Save & Select'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            widget.onSaveCustomSwatch?.call(_currentColor);
            Navigator.pop(context, _currentColor);
          },
          child: const Text('Use Color'),
        ),
      ],
    );
  }

  void _updateSv(Offset pos, double width, double height) {
    final s = (pos.dx / width).clamp(0.0, 1.0);
    final v = (1.0 - pos.dy / height).clamp(0.0, 1.0);
    setState(() {
      _hsv = _hsv.withSaturation(s).withValue(v);
      _hexCtrl.text = _toHex(_currentColor);
    });
  }

  Widget _swatchChip(Color swatch) {
    final isSelected = _currentColor.toARGB32() == swatch.withValues(alpha: _alpha).toARGB32();
    return GestureDetector(
      onTap: () => _setColor(swatch),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: swatch,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? Theme.of(context).colorScheme.primary : Colors.white30,
            width: isSelected ? 3 : 1,
          ),
        ),
      ),
    );
  }

  Widget _sliderRow(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    Color? activeColor,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            activeColor: activeColor,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
