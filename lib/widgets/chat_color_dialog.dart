import 'package:material_ui/material_ui.dart';

/// LJ fork: pick a chat color for the current theme brightness.
/// Returns an ARGB value, 0 for "theme default", or null when cancelled.
Future<int?> showChatColorDialog(
  BuildContext context, {
  required String title,
  required bool background,
  required int current,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final swatches = <Color>[
    if (background && dark) ...[
      Colors.black,
      const Color(0xFF121212),
      const Color(0xFF1E1E1E),
      const Color(0xFF2B2B2B),
    ],
    if (background && !dark) ...[
      Colors.white,
      Colors.grey.shade50,
      Colors.grey.shade100,
      Colors.grey.shade200,
    ],
    if (!background && dark) ...[
      Colors.grey.shade900,
      Colors.grey.shade800,
      Colors.grey.shade700,
      Colors.blueGrey.shade800,
    ],
    if (!background && !dark) ...[
      Colors.white,
      Colors.grey.shade200,
      Colors.grey.shade300,
      Colors.blueGrey.shade100,
    ],
    for (final c in Colors.primaries)
      background
          ? (dark ? Color.lerp(c.shade900, Colors.black, 0.55)! : c.shade50)
          : (dark ? c.shade800 : c.shade100),
  ];
  final hex = TextEditingController(
    text: current == 0
        ? ''
        : current.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase(),
  );
  return showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                dark ? 'For the dark theme' : 'For the light theme',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final c in swatches)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).pop(c.toARGB32()),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                        child: c.toARGB32() == current
                            ? Icon(
                                Icons.check,
                                size: 18,
                                color:
                                    ThemeData.estimateBrightnessForColor(c) ==
                                        Brightness.dark
                                    ? Colors.white
                                    : Colors.black,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: hex,
                decoration: const InputDecoration(
                  labelText: 'Custom color (hex)',
                  hintText: 'e.g. 1A2B3C',
                  prefixText: '#',
                ),
                maxLength: 6,
                onSubmitted: (v) {
                  final n = int.tryParse(v.trim(), radix: 16);
                  if (n != null && v.trim().length == 6) {
                    Navigator.of(context).pop(0xFF000000 | n);
                  }
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(0),
          child: const Text('Default'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            final v = hex.text.trim();
            final n = int.tryParse(v, radix: 16);
            if (n == null || v.length != 6) return;
            Navigator.of(context).pop(0xFF000000 | n);
          },
          child: const Text('Use hex'),
        ),
      ],
    ),
  );
}

/// LJ fork: the app's theme color (your messages, buttons, accents).
/// Returns (color) where null = system color, or null when cancelled.
Future<({Color? color})?> showThemeColorDialog(
  BuildContext context, {
  required Color? current,
  required List<Color?> colors,
  required Color? systemColor,
}) => showDialog<({Color? color})>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Your messages'),
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Also the color of buttons and highlights across the app.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in colors)
                Tooltip(
                  message: c == null ? 'System color' : '',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).pop((color: c)),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c ?? systemColor,
                        shape: BoxShape.circle,
                      ),
                      child: c == current
                          ? const Icon(
                              Icons.check,
                              size: 18,
                              color: Colors.white,
                            )
                          : (c == null
                                ? const Icon(
                                    Icons.phone_android,
                                    size: 16,
                                    color: Colors.white,
                                  )
                                : null),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
    ],
  ),
);
