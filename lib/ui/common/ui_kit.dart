import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// The Folio "F" mark used in the title bar and start centre.
class AppLogo extends StatelessWidget {
  const AppLogo({Key? key, this.size = 22}) : super(key: key);

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B6FF3), Color(0xFF13A05A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      child: Center(
        child: Text(
          'F',
          style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.62,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// A labelled group of ribbon commands.
class RibbonGroup extends StatelessWidget {
  const RibbonGroup({Key? key, required this.label, required this.children, this.minWidth = 0})
      : super(key: key);

  final String label;
  final List<Widget> children;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minWidth: minWidth),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Wps.base(size: 10.5, color: Wps.textTertiary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class RibbonDivider extends StatelessWidget {
  const RibbonDivider({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 62,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      color: Wps.border,
    );
  }
}

enum RibbonButtonSize { small, medium, large }

/// A WPS style ribbon command with an icon and a caption.
class RibbonButton extends StatefulWidget {
  const RibbonButton({
    Key? key,
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
    this.enabled = true,
    this.size = RibbonButtonSize.small,
    this.tooltip,
    this.showLabel = true,
    this.rotateIcon = 0,
  }) : super(key: key);

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool enabled;
  final RibbonButtonSize size;
  final String? tooltip;
  final bool showLabel;
  final double rotateIcon;

  @override
  State<RibbonButton> createState() => _RibbonButtonState();
}

class _RibbonButtonState extends State<RibbonButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final iconSize = widget.size == RibbonButtonSize.large ? 22.0 : 17.0;
    final width = widget.size == RibbonButtonSize.large ? 58.0 : 30.0;
    final height = widget.size == RibbonButtonSize.large ? 62.0 : 30.0;

    final content = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform.rotate(
          angle: widget.rotateIcon,
          child: Icon(
            widget.icon,
            size: iconSize,
            color: !widget.enabled
                ? Wps.textTertiary.withOpacity(0.5)
                : widget.active
                    ? Wps.primary
                    : Wps.textSecondary,
          ),
        ),
        if (widget.showLabel && widget.size == RibbonButtonSize.large) ...[
          const SizedBox(height: 4),
          Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Wps.base(
              size: 11,
              color: widget.enabled ? Wps.text : Wps.textTertiary,
              weight: widget.active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ],
    );

    final button = MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: widget.active
                ? Wps.primarySoft
                : _hover && widget.enabled
                    ? Wps.ribbonHover
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: content,
        ),
      ),
    );

    final wrapped = widget.tooltip == null ? button : Tooltip(message: widget.tooltip!, child: button);
    return wrapped;
  }
}

/// Icon + caption laid out horizontally (used in the status bar and dialogs).
class ToolbarButton extends StatefulWidget {
  const ToolbarButton({
    Key? key,
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
    this.enabled = true,
    this.color,
  }) : super(key: key);

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool enabled;
  final Color? color;

  @override
  State<ToolbarButton> createState() => _ToolbarButtonState();
}

class _ToolbarButtonState extends State<ToolbarButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: widget.active
                ? Wps.primarySoft
                : _hover
                    ? Wps.ribbonHover
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon,
                  size: 15,
                  color: widget.enabled
                      ? (widget.active ? Wps.primary : (widget.color ?? Wps.textSecondary))
                      : Wps.textTertiary.withOpacity(0.5)),
              const SizedBox(width: 5),
              Text(
                widget.label,
                style: Wps.base(
                  size: 12,
                  color: widget.enabled ? Wps.text : Wps.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact drop-down used for font family / size / style selectors.
class RibbonCombo extends StatelessWidget {
  const RibbonCombo({
    Key? key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.width = 116,
    this.height = 24,
    this.itemBuilder,
    this.hint,
    this.enabled = true,
  }) : super(key: key);

  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;
  final double width;
  final double height;
  final Widget Function(String)? itemBuilder;
  final String? hint;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: PopupMenuButton<String>(
        enabled: enabled,
        tooltip: hint ?? value,
        padding: EdgeInsets.zero,
        offset: Offset(0, height),
        constraints: BoxConstraints(minWidth: width, maxHeight: 380),
        onSelected: onChanged,
        itemBuilder: (context) => items
            .map((item) => PopupMenuItem<String>(
                  value: item,
                  height: 32,
                  child: itemBuilder?.call(item) ??
                      Text(item, style: Wps.base(size: 12.5), overflow: TextOverflow.ellipsis),
                ))
            .toList(),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Wps.borderStrong),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Wps.base(size: 12.5),
                ),
              ),
              const Icon(Icons.arrow_drop_down, size: 16, color: Wps.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// A colour swatch command that opens the suite colour dialog.
class RibbonColorButton extends StatelessWidget {
  const RibbonColorButton({
    Key? key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onPick,
    this.tooltip,
  }) : super(key: key);

  final IconData icon;
  final String label;
  final int? color;
  final ValueChanged<int?> onPick;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? label,
      child: InkWell(
        onTap: () async {
          final picked = await showColorDialog(context, color, title: label);
          if (picked != null) onPick(picked.color);
        },
        child: SizedBox(
          width: 34,
          height: 30,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: Wps.textSecondary),
              const SizedBox(height: 2),
              Container(
                width: 20,
                height: 4,
                decoration: BoxDecoration(
                  color: color == null ? Colors.transparent : Color(color!),
                  border: Border.all(color: Wps.borderStrong, width: color == null ? 1 : 0),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ColorSelection {
  ColorSelection(this.color);
  final int? color;
}

/// Suite colour picker: theme palette + standard colours + recent + custom hex.
Future<ColorSelection?> showColorDialog(BuildContext context, int? current, {String title = '颜色'}) async {
  final controller = TextEditingController(
    text: current == null ? '' : (current & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase(),
  );
  int? selected = current;
  return showDialog<ColorSelection>(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return Dialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            child: SizedBox(
              width: 336,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Wps.base(size: 14, weight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    Text('主题颜色', style: Wps.base(size: 11.5, color: Wps.textTertiary)),
                    const SizedBox(height: 6),
                    _SwatchGrid(
                      colors: Wps.swatches,
                      selected: selected,
                      onSelect: (c) => setState(() => selected = c),
                    ),
                    const SizedBox(height: 14),
                    Text('标准色', style: Wps.base(size: 11.5, color: Wps.textTertiary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: const [
                        0xFF000000, 0xFF7F7F7F, 0xFF404040, 0xFF1B6FF3, 0xFF13A05A,
                        0xFFF2994A, 0xFFEB5757, 0xFF9B51E0, 0xFFFFD966, 0xFFFFFFFF,
                      ]
                          .map((c) => _Swatch(color: c, selected: selected == c, onTap: () => setState(() => selected = c)))
                          .toList(),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text('自定义', style: Wps.base(size: 11.5, color: Wps.textTertiary)),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 96,
                          height: 28,
                          child: TextField(
                            controller: controller,
                            style: Wps.base(size: 12),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixText: '#',
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(3),
                                borderSide: const BorderSide(color: Wps.borderStrong),
                              ),
                            ),
                            onChanged: (value) {
                              final parsed = int.tryParse(value.replaceAll('#', ''), radix: 16);
                              if (parsed != null && value.length == 6) {
                                setState(() => selected = 0xFF000000 | parsed);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(ColorSelection(null)),
                          child: Text('自动', style: Wps.base(size: 12.5, color: Wps.textSecondary)),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text('取消', style: Wps.base(size: 12.5, color: Wps.textSecondary)),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            primary: Wps.primary,
                            onPrimary: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                            minimumSize: const Size(72, 34),
                          ),
                          onPressed: () => Navigator.of(context).pop(ColorSelection(selected)),
                          child: Text('确定', style: Wps.base(size: 12.5, color: Colors.white)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _SwatchGrid extends StatelessWidget {
  const _SwatchGrid({required this.colors, required this.selected, required this.onSelect});

  final List<int> colors;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 12,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      children: colors
          .map((c) => _Swatch(color: c, selected: selected == c, onTap: () => onSelect(c)))
          .toList(),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.selected, required this.onTap});

  final int color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: Color(color),
          borderRadius: BorderRadius.circular(2),
          border: Border.all(
            color: selected ? Wps.primary : const Color(0xFFD8DCE3),
            width: selected ? 2 : 1,
          ),
        ),
      ),
    );
  }
}

/// Standard dialog chrome used for page setup, insert table, etc.
class FolioDialog extends StatelessWidget {
  const FolioDialog({
    Key? key,
    required this.title,
    required this.child,
    this.actions,
    this.width = 420,
    this.subtitle,
    this.icon,
  }) : super(key: key);

  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget>? actions;
  final double width;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 0),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: Wps.primary),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: Wps.base(size: 15, weight: FontWeight.w600)),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(subtitle!, style: Wps.base(size: 12, color: Wps.textTertiary)),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18, color: Wps.textTertiary),
                    onPressed: () => Navigator.of(context).pop(),
                    splashRadius: 16,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.symmetric(horizontal: 20), child: child)),
            const SizedBox(height: 16),
            if (actions != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: actions!),
              ),
          ],
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({Key? key, required this.label, this.onTap, this.icon}) : super(key: key);

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        primary: Wps.primary,
        onPrimary: Colors.white,
        elevation: 0,
        minimumSize: const Size(80, 34),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: Colors.white),
            const SizedBox(width: 6),
          ],
          Text(label, style: Wps.base(size: 12.5, color: Colors.white)),
        ],
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({Key? key, required this.label, this.onTap}) : super(key: key);

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: Wps.borderStrong),
        primary: Wps.text,
        minimumSize: const Size(72, 34),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      onPressed: onTap,
      child: Text(label, style: Wps.base(size: 12.5)),
    );
  }
}

/// A settings row with a label on the left and a control on the right.
class FieldRow extends StatelessWidget {
  const FieldRow({Key? key, required this.label, required this.child, this.width = 180}) : super(key: key);

  final String label;
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 86, child: Text(label, style: Wps.base(size: 12.5, color: Wps.textSecondary))),
          SizedBox(width: width, child: child),
        ],
      ),
    );
  }
}

class ToastBar extends StatelessWidget {
  const ToastBar({Key? key, required this.message, this.isError = false}) : super(key: key);

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: isError ? const Color(0xFFB42318) : const Color(0xFF1F2329),
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(isError ? Icons.error_outline : Icons.check_circle_outline,
                size: 15, color: Colors.white70),
            const SizedBox(width: 8),
            Text(message, style: Wps.base(size: 12.5, color: Colors.white)),
          ],
        ),
      ),
    );
  }
}
