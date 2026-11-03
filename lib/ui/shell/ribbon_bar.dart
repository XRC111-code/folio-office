import 'package:flutter/material.dart';

import '../../app/theme.dart';

class RibbonTabSpec {
  const RibbonTabSpec({required this.label, required this.builder});

  final String label;
  final WidgetBuilder builder;
}

/// The tabbed ribbon. Mirrors WPS: a strip of tabs, a swipeable command area,
/// and a "collapse" affordance at the right edge.
class RibbonBar extends StatelessWidget {
  const RibbonBar({
    Key? key,
    required this.tabs,
    required this.activeIndex,
    required this.onTabChanged,
    required this.onFile,
    required this.onToggleCollapse,
    required this.collapsed,
    this.trailing,
  }) : super(key: key);

  final List<RibbonTabSpec> tabs;
  final int activeIndex;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onFile;
  final VoidCallback onToggleCollapse;
  final bool collapsed;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Wps.ribbon,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 30,
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: Wps.border)),
            ),
            child: Row(
              children: [
                const SizedBox(width: 6),
                _FileTab(onTap: onFile),
                for (var i = 0; i < tabs.length; i++)
                  _RibbonTab(
                    label: tabs[i].label,
                    active: i == activeIndex && !collapsed,
                    onTap: () => onTabChanged(i),
                  ),
                const Spacer(),
                if (trailing != null) trailing!,
                IconButton(
                  tooltip: collapsed ? '展开功能区' : '折叠功能区',
                  onPressed: onToggleCollapse,
                  icon: Icon(
                    collapsed ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
                    size: 18,
                    color: Wps.textTertiary,
                  ),
                  splashRadius: 14,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
          if (!collapsed)
            Container(
              height: Wps.ribbonHeight,
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Wps.ribbon,
                border: Border(bottom: BorderSide(color: Wps.border)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(width: 4),
                    ..._buildTab(context),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildTab(BuildContext context) {
    if (tabs.isEmpty) return const [];
    final index = activeIndex.clamp(0, tabs.length - 1) as int;
    return [tabs[index].builder(context)];
  }

}

/// Thin vertical separator between ribbon groups.
class RibbonDividerGap extends StatelessWidget {
  const RibbonDividerGap({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 58,
      margin: const EdgeInsets.symmetric(vertical: 8),
      color: Wps.border,
    );
  }
}

class _FileTab extends StatefulWidget {
  const _FileTab({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_FileTab> createState() => _FileTabState();
}

class _FileTabState extends State<_FileTab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _hover ? Wps.primary : Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          ),
          alignment: Alignment.center,
          child: Text(
            '文件',
            style: Wps.base(
              size: 12.5,
              color: _hover ? Colors.white : Wps.primary,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _RibbonTab extends StatefulWidget {
  const _RibbonTab({required this.label, required this.active, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_RibbonTab> createState() => _RibbonTabState();
}

class _RibbonTabState extends State<_RibbonTab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: widget.active ? Wps.ribbon : (_hover ? Wps.ribbonHover : Colors.transparent),
            border: Border(
              bottom: BorderSide(color: widget.active ? Wps.primary : Colors.transparent, width: 2),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            widget.label,
            style: Wps.base(
              size: 12.5,
              color: widget.active ? Wps.primary : Wps.text,
              weight: widget.active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}
