import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/units.dart';
import '../../model/text/text_document.dart';
import '../common/ui_kit.dart';
import '../shell/ribbon_bar.dart';
import 'writer_controller.dart';

List<RibbonTabSpec> writerRibbonTabs(WriterController controller) {
  return <RibbonTabSpec>[
    RibbonTabSpec(
      label: '开始',
      builder: (context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => _homeTab(context, controller),
      ),
    ),
    RibbonTabSpec(
      label: '插入',
      builder: (context) => _insertTab(context, controller),
    ),
    RibbonTabSpec(
      label: '页面布局',
      builder: (context) => _pageTab(context, controller),
    ),
    RibbonTabSpec(
      label: '视图',
      builder: (context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => _viewTab(context, controller),
      ),
    ),
  ];
}

Widget _homeTab(BuildContext context, WriterController controller) {
  final doc = controller.document;
  final block = controller.activeBlock;
  final family = block?.base.fontFamily ?? doc.defaultFont;
  final size = block?.base.fontSize?.toStringAsFixed(1) ?? doc.defaultFontSize.toStringAsFixed(1);
  final sizeLabel = size.endsWith('.0') ? size.substring(0, size.length - 2) : size;

  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '剪贴板', children: [
        RibbonButton(
          icon: Icons.content_paste,
          label: '粘贴',
          size: RibbonButtonSize.large,
          onTap: controller.paste,
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RibbonButton(icon: Icons.content_cut, label: '剪切', onTap: controller.cutSelection, tooltip: '剪切'),
            RibbonButton(icon: Icons.content_copy, label: '复制', onTap: controller.copySelection, tooltip: '复制'),
          ],
        ),
        RibbonButton(icon: Icons.format_paint_outlined, label: '格式刷', onTap: null, tooltip: '格式刷（演示占位）'),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '字体', minWidth: 300, children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RibbonCombo(
              value: family,
              items: _mergeUnique(Wps.fonts, family),
              width: 124,
              onChanged: controller.setFontFamily,
            ),
            const SizedBox(height: 4),
            Row(children: [
              RibbonCombo(
                value: sizeLabel,
                items: _mergeUnique(Wps.fontSizes, sizeLabel),
                width: 60,
                onChanged: (value) {
                  final parsed = double.tryParse(value);
                  if (parsed != null) controller.setFontSize(parsed);
                },
              ),
              const SizedBox(width: 3),
              RibbonButton(
                icon: Icons.format_size,
                label: '增大字号',
                tooltip: '增大字号',
                onTap: controller.increaseFontSize,
              ),
              RibbonButton(
                icon: Icons.text_decrease_outlined,
                label: '减小字号',
                tooltip: '减小字号',
                onTap: controller.decreaseFontSize,
              ),
            ]),
          ],
        ),
        const SizedBox(width: 4),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(children: [
              _fmtToggle(Icons.format_bold, '加粗 (Ctrl+B)', controller.isBold, controller.toggleBold),
              _fmtToggle(Icons.format_italic, '倾斜 (Ctrl+I)', controller.isItalic, controller.toggleItalic),
              _fmtToggle(Icons.format_underline, '下划线 (Ctrl+U)', controller.isUnderline, controller.toggleUnderline),
              _fmtToggle(Icons.format_strikethrough, '删除线', false, controller.toggleStrike),
            ]),
            Row(children: [
              RibbonColorButton(
                icon: Icons.format_color_text,
                label: '字体颜色',
                color: block?.base.color,
                onPick: controller.setColor,
              ),
              RibbonColorButton(
                icon: Icons.border_color_outlined,
                label: '突出显示',
                color: block?.base.highlight,
                onPick: controller.setHighlight,
              ),
              RibbonButton(icon: Icons.clear, label: '清除格式', tooltip: '清除字符格式', onTap: () {
                final id = controller.activeBlockId;
                if (id == null) return;
                final b = controller.activeBlock!;
                controller.document.pushUndo('清除格式');
                b.clearCharFormats();
                b.base = CharFormat.empty.copyWith(fontSize: doc.defaultFontSize);
                controller.document.touch();
              }),
            ]),
          ],
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '段落', children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(children: [
              RibbonButton(
                icon: Icons.format_list_bulleted,
                label: '项目符号',
                tooltip: '项目符号',
                active: block?.type == BlockType.bullet,
                onTap: () => controller.toggleList(BlockType.bullet),
              ),
              RibbonButton(
                icon: Icons.format_list_numbered,
                label: '编号',
                tooltip: '编号',
                active: block?.type == BlockType.numbered,
                onTap: () => controller.toggleList(BlockType.numbered),
              ),
              RibbonButton(
                icon: Icons.format_indent_decrease,
                label: '减少缩进',
                tooltip: '减少缩进',
                onTap: () => controller.setIndent(-18),
              ),
              RibbonButton(
                icon: Icons.format_indent_increase,
                label: '增加缩进',
                tooltip: '增加缩进',
                onTap: () => controller.setIndent(18),
              ),
            ]),
            Row(children: [
              for (var i = 0; i < 4; i++)
                RibbonButton(
                  icon: [
                    Icons.format_align_left,
                    Icons.format_align_center,
                    Icons.format_align_right,
                    Icons.format_align_justify,
                  ][i],
                  label: ['左对齐', '居中', '右对齐', '两端对齐'][i],
                  tooltip: ['左对齐', '居中', '右对齐', '两端对齐'][i],
                  active: (block?.align ?? 0) == i,
                  onTap: () => controller.setAlign(i),
                ),
              RibbonCombo(
                value: _lineHeightLabel(block?.lineHeight ?? 1.5),
                items: const ['1.0', '1.15', '1.5', '1.75', '2.0', '2.5', '3.0'],
                width: 54,
                height: 22,
                hint: '行距',
                onChanged: (v) {
                  final parsed = double.tryParse(v);
                  if (parsed != null) controller.setLineHeight(parsed);
                },
              ),
            ]),
          ],
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '样式', children: [
        for (final entry in const <BlockType>[BlockType.body, BlockType.heading1, BlockType.heading2, BlockType.heading3])
          RibbonButton(
            icon: entry == BlockType.body ? Icons.notes : Icons.title,
            label: entry.label,
            size: RibbonButtonSize.large,
            active: (block?.type ?? BlockType.body) == entry,
            onTap: () => controller.setBlockType(entry),
          ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '编辑', children: [
        RibbonButton(
          icon: Icons.undo,
          label: '撤销',
          size: RibbonButtonSize.large,
          tooltip: '撤销 (Ctrl+Z)',
          enabled: controller.document.canUndo,
          onTap: controller.undo,
        ),
        RibbonButton(
          icon: Icons.redo,
          label: '重做',
          size: RibbonButtonSize.large,
          tooltip: '重做 (Ctrl+Y)',
          enabled: controller.document.canRedo,
          onTap: controller.redo,
        ),
        RibbonButton(
          icon: Icons.playlist_remove,
          label: '删除段落',
          tooltip: '删除当前段落',
          onTap: controller.deleteParagraph,
        ),
      ]),
    ],
  );
}

Widget _fmtToggle(IconData icon, String tooltip, bool active, VoidCallback onTap) {
  return Builder(builder: (context) {
    return RibbonButton(icon: icon, label: tooltip, tooltip: tooltip, active: active, onTap: onTap);
  });
}

Widget _insertTab(BuildContext context, WriterController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '表格', children: [
        RibbonButton(
          icon: Icons.table_chart_outlined,
          label: '表格',
          size: RibbonButtonSize.large,
          onTap: () => _showInsertTable(context, controller),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '页面', children: [
        RibbonButton(
          icon: Icons.insert_page_break,
          label: '分页符',
          size: RibbonButtonSize.large,
          onTap: controller.insertPageBreak,
        ),
        RibbonButton(
          icon: Icons.short_text,
          label: '页眉页脚',
          size: RibbonButtonSize.large,
          onTap: () => _showHeaderFooter(context, controller),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '插图', children: [
        RibbonButton(
          icon: Icons.image_outlined,
          label: '图片',
          size: RibbonButtonSize.large,
          enabled: false,
          tooltip: '图片插入为后续版本功能',
          onTap: () {},
        ),
        RibbonButton(
          icon: Icons.text_format,
          label: '艺术字',
          size: RibbonButtonSize.large,
          enabled: false,
          onTap: () {},
        ),
        RibbonButton(
          icon: Icons.horizontal_rule,
          label: '分隔线',
          size: RibbonButtonSize.large,
          onTap: () => controller.insertParagraph(),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '文本', children: [
        RibbonButton(
          icon: Icons.schedule,
          label: '日期时间',
          size: RibbonButtonSize.large,
          onTap: () => _insertDateTime(context, controller),
        ),
        RibbonButton(
          icon: Icons.format_quote,
          label: '引用',
          size: RibbonButtonSize.large,
          onTap: () => controller.setBlockType(BlockType.quote),
        ),
      ]),
    ],
  );
}

Widget _pageTab(BuildContext context, WriterController controller) {
  final setup = controller.document.pageSetup;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '页面设置', children: [
        RibbonButton(
          icon: Icons.settings_outlined,
          label: '页面设置',
          size: RibbonButtonSize.large,
          onTap: () => _showPageSetup(context, controller),
        ),
        RibbonButton(
          icon: Icons.crop_landscape,
          label: '纸张方向',
          size: RibbonButtonSize.large,
          onTap: () {
            controller.document.pushUndo('纸张方向');
            setup.orientation = setup.orientation == PageOrientation.portrait
                ? PageOrientation.landscape
                : PageOrientation.portrait;
            controller.document.touch();
          },
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '纸张', children: [
        RibbonCombo(
          value: setup.paperLabel,
          items: const ['A4', 'A5', 'B5', 'Letter', 'Legal'],
          width: 96,
          onChanged: (value) {
            controller.document.pushUndo('纸张大小');
            setup.paper = {
              'A4': PaperSize.a4,
              'A5': PaperSize.a5,
              'B5': PaperSize.b5,
              'Letter': PaperSize.letter,
              'Legal': PaperSize.legal,
            }[value]!;
            controller.document.touch();
          },
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '页边距', children: [
        RibbonCombo(
          value: _marginPresetLabel(setup),
          items: const ['常规', '窄', '适中', '宽'],
          width: 90,
          onChanged: (value) {
            controller.document.pushUndo('页边距');
            switch (value) {
              case '窄':
                setup
                  ..marginTopPt = 36
                  ..marginBottomPt = 36
                  ..marginLeftPt = 36
                  ..marginRightPt = 36;
                break;
              case '适中':
                setup
                  ..marginTopPt = 72
                  ..marginBottomPt = 72
                  ..marginLeftPt = 60
                  ..marginRightPt = 60;
                break;
              case '宽':
                setup
                  ..marginTopPt = 72
                  ..marginBottomPt = 72
                  ..marginLeftPt = 108
                  ..marginRightPt = 108;
                break;
              default:
                setup
                  ..marginTopPt = 72
                  ..marginBottomPt = 72
                  ..marginLeftPt = 72
                  ..marginRightPt = 72;
            }
            controller.document.touch();
          },
        ),
      ]),
    ],
  );
}

Widget _viewTab(BuildContext context, WriterController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '显示', children: [
        RibbonButton(
          icon: Icons.straighten,
          label: '标尺',
          size: RibbonButtonSize.large,
          active: controller.showRuler,
          onTap: controller.toggleRuler,
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '缩放', children: [
        RibbonCombo(
          value: '${(controller.zoom * 100).round()}%',
          items: const ['50%', '75%', '100%', '125%', '150%', '200%'],
          width: 84,
          onChanged: (value) {
            final parsed = int.tryParse(value.replaceAll('%', ''));
            if (parsed != null) controller.setZoom(parsed / 100);
          },
        ),
        RibbonButton(
          icon: Icons.fit_screen,
          label: '页宽',
          size: RibbonButtonSize.large,
          onTap: () => controller.setZoom(1.0),
        ),
      ]),
    ],
  );
}

// -----------------------------------------------------------------------------
// Dialogs
// -----------------------------------------------------------------------------

Future<void> _showInsertTable(BuildContext context, WriterController controller) async {
  final rowsController = TextEditingController(text: '3');
  final colsController = TextEditingController(text: '3');
  await showDialog<void>(
    context: context,
    builder: (context) => FolioDialog(
      title: '插入表格',
      icon: Icons.table_chart_outlined,
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FieldRow(
            label: '行数',
            width: 100,
            child: TextField(
              controller: rowsController,
              style: Wps.base(size: 13),
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
            ),
          ),
          FieldRow(
            label: '列数',
            width: 100,
            child: TextField(
              controller: colsController,
              style: Wps.base(size: 13),
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
            ),
          ),
        ],
      ),
      actions: [
        SecondaryButton(label: '取消', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        PrimaryButton(
          label: '确定',
          onTap: () {
            final rows = int.tryParse(rowsController.text) ?? 3;
            final cols = int.tryParse(colsController.text) ?? 3;
            Navigator.of(context).pop();
            controller.insertTable(rows.clamp(1, 30), cols.clamp(1, 12));
          },
        ),
      ],
    ),
  );
}

Future<void> _showPageSetup(BuildContext context, WriterController controller) async {
  final setup = controller.document.pageSetup.copy();
  final margins = <String, TextEditingController>{
    '上': TextEditingController(text: Units.pxToCm(Units.ptToPx(setup.marginTopPt)).toStringAsFixed(2)),
    '下': TextEditingController(text: Units.pxToCm(Units.ptToPx(setup.marginBottomPt)).toStringAsFixed(2)),
    '左': TextEditingController(text: Units.pxToCm(Units.ptToPx(setup.marginLeftPt)).toStringAsFixed(2)),
    '右': TextEditingController(text: Units.pxToCm(Units.ptToPx(setup.marginRightPt)).toStringAsFixed(2)),
  };
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => FolioDialog(
        title: '页面设置',
        icon: Icons.description_outlined,
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('纸张', style: Wps.base(size: 12, weight: FontWeight.w600, color: Wps.textSecondary)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: PaperSize.values.map((p) {
                final label = {
                  PaperSize.a4: 'A4',
                  PaperSize.a5: 'A5',
                  PaperSize.b5: 'B5',
                  PaperSize.letter: 'Letter',
                  PaperSize.legal: 'Legal',
                }[p]!;
                return ChoiceChip(
                  label: Text(label, style: Wps.base(size: 12)),
                  selected: setup.paper == p,
                  onSelected: (_) => setState(() => setup.paper = p),
                  selectedColor: Wps.primarySoft,
                  backgroundColor: const Color(0xFFF5F7FA),
                  side: BorderSide(color: setup.paper == p ? Wps.primary : Wps.border),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            Text('方向', style: Wps.base(size: 12, weight: FontWeight.w600, color: Wps.textSecondary)),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final entry in const {
                  PageOrientation.portrait: '纵向',
                  PageOrientation.landscape: '横向',
                }.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.value, style: Wps.base(size: 12)),
                      selected: setup.orientation == entry.key,
                      onSelected: (_) => setState(() => setup.orientation = entry.key),
                      selectedColor: Wps.primarySoft,
                      backgroundColor: const Color(0xFFF5F7FA),
                      side: BorderSide(
                          color: setup.orientation == entry.key ? Wps.primary : Wps.border),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('页边距 (cm)', style: Wps.base(size: 12, weight: FontWeight.w600, color: Wps.textSecondary)),
            const SizedBox(height: 6),
            Row(
              children: margins.entries.map((entry) {
                return Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Row(
                    children: [
                      Text(entry.key, style: Wps.base(size: 12, color: Wps.textSecondary)),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 62,
                        child: TextField(
                          controller: entry.value,
                          style: Wps.base(size: 12),
                          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
        actions: [
          SecondaryButton(label: '取消', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 8),
          PrimaryButton(
            label: '应用',
            onTap: () {
              double read(String key, double fallbackPt) {
                final cm = double.tryParse(margins[key]!.text);
                return cm == null ? fallbackPt : Units.pxToPt(Units.cmToPx(cm));
              }

              controller.document.pushUndo('页面设置');
              setup
                ..marginTopPt = read('上', setup.marginTopPt)
                ..marginBottomPt = read('下', setup.marginBottomPt)
                ..marginLeftPt = read('左', setup.marginLeftPt)
                ..marginRightPt = read('右', setup.marginRightPt);
              controller.document.pageSetup = setup;
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    ),
  );
}

Future<void> _showHeaderFooter(BuildContext context, WriterController controller) async {
  final header = TextEditingController(text: controller.document.headerText);
  final footer = TextEditingController(text: controller.document.footerText);
  var showNumber = controller.document.showPageNumber;
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => FolioDialog(
        title: '页眉和页脚',
        icon: Icons.short_text,
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FieldRow(
              label: '页眉',
              width: 260,
              child: TextField(
                controller: header,
                style: Wps.base(size: 12.5),
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
              ),
            ),
            FieldRow(
              label: '页脚',
              width: 260,
              child: TextField(
                controller: footer,
                style: Wps.base(size: 12.5),
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
              ),
            ),
            FieldRow(
              label: '页码',
              width: 260,
              child: Row(
                children: [
                  Checkbox(
                    value: showNumber,
                    onChanged: (value) => setState(() => showNumber = value ?? false),
                    visualDensity: VisualDensity.compact,
                  ),
                  Text('在页脚显示页码', style: Wps.base(size: 12.5)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          SecondaryButton(label: '取消', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 8),
          PrimaryButton(
            label: '确定',
            onTap: () {
              controller.document.pushUndo('页眉页脚');
              controller.document
                ..headerText = header.text
                ..footerText = footer.text
                ..showPageNumber = showNumber
                ..touch();
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    ),
  );
}

void _insertDateTime(BuildContext context, WriterController controller) {
  final now = DateTime.now();
  final text =
      '${now.year}年${now.month}月${now.day}日 ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  final editor = controller.activeEditor;
  if (editor == null) return;
  controller.document.pushUndo('插入日期');
  final offset = editor.selection.isValid ? editor.selection.start : editor.text.length;
  editor.value = TextEditingValue(
    text: editor.text.replaceRange(offset, offset, text),
    selection: TextSelection.collapsed(offset: offset + text.length),
  );
}

List<String> _mergeUnique(List<String> base, String extra) {
  final list = List<String>.from(base);
  if (!list.contains(extra)) list.insert(0, extra);
  return list;
}

String _lineHeightLabel(double value) {
  final text = value.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

String _marginPresetLabel(PageSetup setup) {
  final top = Units.ptToPx(setup.marginTopPt);
  final narrow = Units.cmToPx(0.95);
  if ((top - narrow).abs() < 4) return '窄';
  if ((top - Units.cmToPx(1.9)).abs() < 6) return '常规';
  if ((top - Units.cmToPx(2.86)).abs() < 6) return '宽';
  return '自定义';
}
