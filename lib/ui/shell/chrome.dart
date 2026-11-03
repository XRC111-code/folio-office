import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/document.dart';
import '../common/ui_kit.dart';

IconData iconForKind(DocKind kind) {
  switch (kind) {
    case DocKind.text:
      return Icons.description_outlined;
    case DocKind.sheet:
      return Icons.table_chart_outlined;
    case DocKind.slide:
      return Icons.slideshow_outlined;
  }
}

Color colorForKind(DocKind kind) {
  switch (kind) {
    case DocKind.text:
      return const Color(0xFF2B6CF6);
    case DocKind.sheet:
      return const Color(0xFF13A05A);
    case DocKind.slide:
      return const Color(0xFFF2994A);
  }
}

/// Window chrome: logo, quick access toolbar, document title, search and the
/// decorative window buttons (the app runs in a browser or a borderless window).
class TitleBar extends StatelessWidget {
  const TitleBar({
    Key? key,
    required this.state,
    required this.onSave,
    required this.onUndo,
    required this.onRedo,
    required this.onOpenBackstage,
    required this.onNew,
  }) : super(key: key);

  final AppState state;
  final VoidCallback onSave;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onOpenBackstage;
  final void Function(DocKind) onNew;

  @override
  Widget build(BuildContext context) {
    final doc = state.activeDocument;
    // Phones get a reduced chrome: search, quick actions and the window
    // buttons are desktop affordances that would overflow a 360dp bar.
    final compact = MediaQuery.of(context).size.width < 700;
    return Container(
      height: 40,
      color: Colors.white,
      child: Row(
        children: [
          const SizedBox(width: 10),
          InkWell(
            onTap: onOpenBackstage,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                children: [
                  const AppLogo(size: 20),
                  const SizedBox(width: 7),
                  Text('Folio Office',
                      style: Wps.base(size: 12.5, weight: FontWeight.w600)),
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_drop_down,
                      size: 16, color: Wps.textTertiary),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (!compact) ...[
            _QuickAction(
                icon: Icons.save_outlined,
                tooltip: '保存 (Ctrl+S)',
                onTap: doc == null ? null : onSave),
            _QuickAction(
                icon: Icons.undo,
                tooltip: '撤销 (Ctrl+Z)',
                onTap: doc == null ? null : onUndo),
            _QuickAction(
                icon: Icons.redo,
                tooltip: '重做 (Ctrl+Y)',
                onTap: doc == null ? null : onRedo),
          ],
          Expanded(
            child: Center(
              child: Text(
                doc == null ? 'Folio Office' : '${doc.title} - Folio Office',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Wps.base(size: 12, color: Wps.textSecondary),
              ),
            ),
          ),
          if (!compact)
            Container(
              width: 180,
              height: 26,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                  color: const Color(0xFFF3F5F8),
                  borderRadius: BorderRadius.circular(13)),
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  const Icon(Icons.search, size: 14, color: Wps.textTertiary),
                  const SizedBox(width: 6),
                  Text('搜索功能、命令',
                      style: Wps.base(size: 11.5, color: Wps.textTertiary)),
                ],
              ),
            ),
          const CircleAvatar(
              radius: 11,
              backgroundColor: Wps.primary,
              child: Text('F',
                  style: TextStyle(color: Colors.white, fontSize: 11))),
          const SizedBox(width: 12),
          if (!compact) ...[
            _WindowButton(icon: Icons.remove),
            _WindowButton(icon: Icons.crop_square),
            _WindowButton(icon: Icons.close, danger: true),
            const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }
}

class _QuickAction extends StatefulWidget {
  const _QuickAction({required this.icon, required this.tooltip, this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  State<_QuickAction> createState() => _QuickActionState();
}

class _QuickActionState extends State<_QuickAction> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 28,
            height: 26,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: _hover && enabled ? Wps.ribbonHover : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(widget.icon,
                size: 15,
                color: enabled
                    ? Wps.textSecondary
                    : Wps.textTertiary.withOpacity(0.45)),
          ),
        ),
      ),
    );
  }
}

class _WindowButton extends StatelessWidget {
  const _WindowButton({required this.icon, this.danger = false});

  final IconData icon;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {},
      child: SizedBox(
        width: 30,
        height: 40,
        child: Icon(icon,
            size: 14,
            color: danger ? const Color(0xFFC04040) : Wps.textTertiary),
      ),
    );
  }
}

/// Document tab strip (WPS' multi document workspace).
class DocumentTabStrip extends StatelessWidget {
  const DocumentTabStrip({
    Key? key,
    required this.state,
    required this.onActivate,
    required this.onClose,
    required this.onNewTab,
  }) : super(key: key);

  final AppState state;
  final ValueChanged<int> onActivate;
  final ValueChanged<int> onClose;
  final VoidCallback onNewTab;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      decoration: const BoxDecoration(
        color: Color(0xFFF1F3F6),
        border: Border(bottom: BorderSide(color: Wps.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: state.documents.length,
              itemBuilder: (context, index) {
                final doc = state.documents[index];
                final active = index == state.activeIndex;
                return _DocTab(
                  doc: doc,
                  active: active,
                  onTap: () => onActivate(index),
                  onClose: () => onClose(index),
                );
              },
            ),
          ),
          InkWell(
            onTap: onNewTab,
            child: const SizedBox(
              width: 34,
              height: 34,
              child: Icon(Icons.add, size: 16, color: Wps.textSecondary),
            ),
          ),
          const VerticalDivider(width: 1, indent: 8, endIndent: 8),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _DocTab extends StatefulWidget {
  const _DocTab(
      {required this.doc,
      required this.active,
      required this.onTap,
      required this.onClose});

  final OfficeDocument doc;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  State<_DocTab> createState() => _DocTabState();
}

class _DocTabState extends State<_DocTab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 128, maxWidth: 220),
          height: 34,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            color: widget.active
                ? Colors.white
                : (_hover ? const Color(0xFFF7F9FC) : Colors.transparent),
            border: Border(
              top: BorderSide(
                  color: widget.active ? Wps.primary : Colors.transparent,
                  width: 2),
              right: const BorderSide(color: Wps.border),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(iconForKind(doc.kind),
                  size: 14, color: colorForKind(doc.kind)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  doc.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Wps.base(
                    size: 12,
                    color: widget.active ? Wps.text : Wps.textSecondary,
                    weight: widget.active ? FontWeight.w500 : FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (doc.dirty)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: const BoxDecoration(
                      color: Wps.accentOrange, shape: BoxShape.circle),
                ),
              InkWell(
                onTap: widget.onClose,
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: Icon(
                    Icons.close,
                    size: 12,
                    color: _hover ? Wps.textSecondary : Colors.transparent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom status bar with page info, statistics and zoom controls.
class StatusBar extends StatelessWidget {
  const StatusBar({
    Key? key,
    required this.state,
    required this.zoom,
    required this.onZoomChanged,
    this.leftExtra,
    this.rightExtra,
  }) : super(key: key);

  final AppState state;
  final double zoom;
  final ValueChanged<double> onZoomChanged;
  final Widget? leftExtra;
  final Widget? rightExtra;

  @override
  Widget build(BuildContext context) {
    final doc = state.activeDocument;
    final compact = MediaQuery.of(context).size.width < 640;
    return Container(
      height: 26,
      decoration: const BoxDecoration(
        color: Color(0xFFF7F8FA),
        border: Border(top: BorderSide(color: Wps.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 10),
          if (doc != null) ...[
            Icon(iconForKind(doc.kind), size: 12, color: Wps.textTertiary),
            const SizedBox(width: 5),
            Text(doc.kind.label,
                style: Wps.base(size: 11.5, color: Wps.textSecondary)),
            const SizedBox(width: 12),
            _StatusText(_pageLabel(doc)),
          ],
          if (leftExtra != null) ...[const SizedBox(width: 12), leftExtra!],
          const Spacer(),
          if (doc != null && !compact) ...[
            _StatusText(doc.statistics),
            const SizedBox(width: 14),
          ],
          if (rightExtra != null) ...[rightExtra!, const SizedBox(width: 12)],
          IconButton(
            tooltip: '缩小',
            onPressed: () => onZoomChanged((zoom - 0.1).clamp(0.4, 2.0)),
            icon: const Icon(Icons.remove, size: 14),
            constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
            padding: EdgeInsets.zero,
          ),
          if (!compact)
            SizedBox(
              width: 96,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 10),
                  activeTrackColor: Wps.primary,
                  inactiveTrackColor: const Color(0xFFE1E5EC),
                  thumbColor: Wps.primary,
                ),
                child: Slider(
                  value: zoom.clamp(0.4, 2.0),
                  min: 0.4,
                  max: 2.0,
                  divisions: 16,
                  onChanged: onZoomChanged,
                ),
              ),
            ),
          IconButton(
            tooltip: '放大',
            onPressed: () => onZoomChanged((zoom + 0.1).clamp(0.4, 2.0)),
            icon: const Icon(Icons.add, size: 14),
            constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
            padding: EdgeInsets.zero,
          ),
          SizedBox(
            width: 46,
            child: Text('${(zoom * 100).round()}%',
                style: Wps.base(size: 11.5, color: Wps.textSecondary)),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  String _pageLabel(OfficeDocument doc) {
    if (doc.kind == DocKind.sheet) {
      return '第 ${doc.pageCount} 个工作表';
    }
    if (doc.kind == DocKind.slide) {
      return doc.statistics;
    }
    return '第 1 页，共 ${doc.pageCount} 页';
  }
}

class _StatusText extends StatelessWidget {
  const _StatusText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: Wps.base(size: 11.5, color: Wps.textSecondary));
  }
}
