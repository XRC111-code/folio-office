import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../model/sheet/cell_format.dart';
import '../../model/sheet/workbook.dart';
import '../common/ui_kit.dart';
import '../shell/ribbon_bar.dart';
import 'sheet_controller.dart';

List<RibbonTabSpec> sheetRibbonTabs(SheetController controller) {
  return <RibbonTabSpec>[
    RibbonTabSpec(
      label: '开始',
      builder: (context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => _homeTab(context, controller),
      ),
    ),
    RibbonTabSpec(label: '插入', builder: (context) => _insertTab(context, controller)),
    RibbonTabSpec(label: '公式', builder: (context) => _formulaTab(context, controller)),
    RibbonTabSpec(label: '数据', builder: (context) => _dataTab(context, controller)),
    RibbonTabSpec(
      label: '视图',
      builder: (context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => _viewTab(context, controller),
      ),
    ),
  ];
}

Widget _homeTab(BuildContext context, SheetController controller) {
  final style = controller.activeStyle;
  final family = style.fontFamily ?? '等线';
  final size = (style.fontSize ?? 11).toStringAsFixed(0);

  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '剪贴板', children: [
        RibbonButton(icon: Icons.content_paste, label: '粘贴', size: RibbonButtonSize.large, onTap: controller.paste),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RibbonButton(icon: Icons.content_cut, label: '剪切', tooltip: '剪切', onTap: controller.cutSelection),
            RibbonButton(icon: Icons.content_copy, label: '复制', tooltip: '复制', onTap: controller.copySelection),
          ],
        ),
        RibbonButton(
          icon: Icons.format_paint_outlined,
          label: '格式刷',
          tooltip: '套用活动单元格格式',
          onTap: () {
            final source = controller.activeStyle;
            controller.applyStyle('套用格式', (_) => source);
          },
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '字体', minWidth: 290, children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RibbonCombo(
              value: family,
              items: _mergeUnique(Wps.fonts, family),
              width: 118,
              onChanged: controller.setFontFamily,
            ),
            const SizedBox(height: 4),
            Row(children: [
              RibbonCombo(
                value: size,
                items: _mergeUnique(const ['9', '10', '11', '12', '14', '16', '18', '20', '24', '28', '36'], size),
                width: 56,
                onChanged: (value) {
                  final parsed = double.tryParse(value);
                  if (parsed != null) controller.setFontSize(parsed);
                },
              ),
              const SizedBox(width: 2),
              RibbonButton(
                icon: Icons.add,
                label: '增大字号',
                tooltip: '增大字号',
                onTap: () => controller.setFontSize((style.fontSize ?? 11) + 1),
              ),
              RibbonButton(
                icon: Icons.remove,
                label: '减小字号',
                tooltip: '减小字号',
                onTap: () => controller.setFontSize((style.fontSize ?? 11) - 1),
              ),
            ]),
          ],
        ),
        const SizedBox(width: 4),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(children: [
              RibbonButton(icon: Icons.format_bold, label: '加粗', tooltip: '加粗 (Ctrl+B)', active: style.bold, onTap: controller.toggleBold),
              RibbonButton(icon: Icons.format_italic, label: '倾斜', tooltip: '倾斜 (Ctrl+I)', active: style.italic, onTap: controller.toggleItalic),
              RibbonButton(icon: Icons.format_underline, label: '下划线', tooltip: '下划线', active: style.underline, onTap: controller.toggleUnderline),
              RibbonButton(icon: Icons.format_strikethrough, label: '删除线', tooltip: '删除线', active: style.strike, onTap: controller.toggleStrike),
            ]),
            Row(children: [
              RibbonColorButton(
                icon: Icons.format_color_text,
                label: '字体颜色',
                color: style.color,
                onPick: controller.setColor,
              ),
              RibbonColorButton(
                icon: Icons.format_color_fill,
                label: '填充颜色',
                color: style.fill,
                onPick: controller.setFill,
              ),
              PopupMenuButton<int>(
                tooltip: '边框',
                onSelected: controller.setBorders,
                itemBuilder: (context) => const [
                  PopupMenuItem<int>(value: 0, height: 32, child: Text('无边框')),
                  PopupMenuItem<int>(value: 15, height: 32, child: Text('所有框线')),
                  PopupMenuItem<int>(value: 5, height: 32, child: Text('上下框线')),
                  PopupMenuItem<int>(value: 10, height: 32, child: Text('左右框线')),
                  PopupMenuItem<int>(value: 4, height: 32, child: Text('下框线')),
                ],
                child: const SizedBox(
                  width: 30,
                  height: 30,
                  child: Icon(Icons.border_all, size: 16, color: Wps.textSecondary),
                ),
              ),
            ]),
          ],
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '对齐', children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(children: [
              for (var i = 0; i < 4; i++)
                RibbonButton(
                  icon: [
                    Icons.format_align_left,
                    Icons.format_align_center,
                    Icons.format_align_right,
                    Icons.wrap_text,
                  ][i],
                  label: ['左对齐', '居中', '右对齐', '自动换行'][i],
                  tooltip: ['左对齐', '居中', '右对齐', '自动换行'][i],
                  active: i == 3 ? style.wrap : style.align == i,
                  onTap: i == 3 ? controller.toggleWrap : () => controller.setAlign(i),
                ),
              RibbonButton(
                icon: Icons.merge_type,
                label: '合并',
                tooltip: '合并后居中',
                active: controller.selection.isSingle == false,
                onTap: controller.mergeCells,
              ),
            ]),
            Row(children: [
              for (var i = 0; i < 3; i++)
                RibbonButton(
                  icon: [
                    Icons.vertical_align_center,
                    Icons.vertical_align_top,
                    Icons.vertical_align_bottom,
                  ][i],
                  label: ['垂直居中', '顶端对齐', '底端对齐'][i],
                  tooltip: ['垂直居中', '顶端对齐', '底端对齐'][i],
                  active: style.verticalAlign == i,
                  onTap: () => controller.setVerticalAlign(i),
                ),
              RibbonButton(
                icon: Icons.grid_off,
                label: '取消合并',
                tooltip: '取消合并单元格',
                onTap: controller.unmergeCells,
              ),
            ]),
          ],
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '数字', children: [
        RibbonButton(
          icon: Icons.attach_money,
          label: '货币',
          tooltip: '货币格式',
          active: style.numFmt == NumFmt.currency,
          onTap: () => controller.setNumFmt(NumFmt.currency),
        ),
        RibbonButton(
          icon: Icons.percent,
          label: '百分比',
          tooltip: '百分比格式',
          active: style.numFmt == NumFmt.percent,
          onTap: () => controller.setNumFmt(NumFmt.percent),
        ),
        RibbonButton(
          icon: Icons.tag,
          label: '千位分隔',
          tooltip: '千位分隔整数',
          active: style.numFmt == NumFmt.integer,
          onTap: () => controller.setNumFmt(NumFmt.integer),
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RibbonCombo(
              value: NumFmt.labels[style.numFmt],
              items: NumFmt.labels,
              width: 108,
              height: 22,
              onChanged: (value) => controller.setNumFmt(NumFmt.labels.indexOf(value)),
            ),
            const SizedBox(height: 4),
            Row(children: [
              RibbonButton(
                icon: Icons.exposure_plus_1,
                label: '增加小数',
                tooltip: '增加小数位',
                onTap: () => controller.setNumFmt(NumFmt.number),
              ),
              RibbonButton(
                icon: Icons.exposure_minus_1,
                label: '减少小数',
                tooltip: '减少小数位',
                onTap: () => controller.setNumFmt(NumFmt.integer),
              ),
            ]),
          ],
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '单元格', children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RibbonButton(icon: Icons.playlist_add, label: '插入行', tooltip: '在上方插入行', onTap: controller.insertRows),
            RibbonButton(icon: Icons.playlist_remove, label: '删除行', tooltip: '删除所选行', onTap: controller.deleteRows),
          ],
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RibbonButton(icon: Icons.view_column, label: '插入列', tooltip: '在左侧插入列', onTap: controller.insertColumns),
            RibbonButton(icon: Icons.view_column_outlined, label: '删除列', tooltip: '删除所选列', onTap: controller.deleteColumns),
          ],
        ),
        RibbonButton(
          icon: Icons.cleaning_services_outlined,
          label: '清除',
          size: RibbonButtonSize.large,
          onTap: controller.clearContents,
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '编辑', children: [
        RibbonButton(
          icon: Icons.undo,
          label: '撤销',
          size: RibbonButtonSize.large,
          enabled: controller.workbook.canUndo,
          onTap: controller.undo,
        ),
        RibbonButton(
          icon: Icons.redo,
          label: '重做',
          size: RibbonButtonSize.large,
          enabled: controller.workbook.canRedo,
          onTap: controller.redo,
        ),
      ]),
    ],
  );
}

Widget _insertTab(BuildContext context, SheetController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '行和列', children: [
        RibbonButton(icon: Icons.playlist_add, label: '插入行', size: RibbonButtonSize.large, onTap: controller.insertRows),
        RibbonButton(icon: Icons.playlist_remove, label: '删除行', size: RibbonButtonSize.large, onTap: controller.deleteRows),
        RibbonButton(icon: Icons.view_column, label: '插入列', size: RibbonButtonSize.large, onTap: controller.insertColumns),
        RibbonButton(icon: Icons.view_column_outlined, label: '删除列', size: RibbonButtonSize.large, onTap: controller.deleteColumns),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '工作表', children: [
        RibbonButton(icon: Icons.add_box_outlined, label: '新建工作表', size: RibbonButtonSize.large, onTap: controller.addSheet),
        RibbonButton(
          icon: Icons.delete_outline,
          label: '删除工作表',
          size: RibbonButtonSize.large,
          onTap: () => controller.deleteSheet(controller.workbook.activeIndex),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '图表', children: [
        RibbonButton(
          icon: Icons.insert_chart_outlined,
          label: '图表',
          size: RibbonButtonSize.large,
          enabled: false,
          tooltip: '图表为后续版本功能',
          onTap: () {},
        ),
        RibbonButton(
          icon: Icons.pivot_table_chart,
          label: '数据透视表',
          size: RibbonButtonSize.large,
          enabled: false,
          onTap: () {},
        ),
      ]),
    ],
  );
}

Widget _formulaTab(BuildContext context, SheetController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '函数库', children: [
        RibbonButton(
          icon: Icons.functions,
          label: '插入函数',
          size: RibbonButtonSize.large,
          onTap: () => _showFunctionDialog(context, controller),
        ),
        RibbonButton(
          icon: Icons.done_all,
          label: '自动求和',
          size: RibbonButtonSize.large,
          onTap: () {
            final sel = controller.selection;
            if (sel.isSingle) {
              final top = sel.minRow > 0 ? sel.minRow - 1 : 0;
              if (top < sel.minRow) {
                controller.commitFromFormulaBar(
                    '=SUM(${CellRef.columnName(sel.minCol)}${top + 1}:${CellRef.columnName(sel.minCol)}${sel.minRow})');
              }
            } else {
              controller.commitFromFormulaBar(
                  '=SUM(${CellRef.encode(sel.minCol, sel.minRow)}:${CellRef.encode(sel.maxCol, sel.maxRow)})');
            }
          },
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '函数', children: [
        for (final name in const ['SUM', 'AVERAGE', 'IF', 'VLOOKUP', 'COUNTIF'])
          RibbonButton(
            icon: Icons.data_object,
            label: name,
            size: RibbonButtonSize.large,
            onTap: () => controller.commitFromFormulaBar('=$name('),
          ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '计算', children: [
        RibbonButton(
          icon: Icons.refresh,
          label: '重新计算',
          size: RibbonButtonSize.large,
          onTap: () {
            controller.workbook.recalculate();
            controller.workbook.touch();
          },
        ),
        RibbonButton(
          icon: Icons.link,
          label: '显示公式',
          size: RibbonButtonSize.large,
          onTap: () {
            final cell = controller.activeCell;
            if (cell.isFormula) {
              controller.setCellText(controller.activeCol, controller.activeRow, cell.formula);
            }
          },
        ),
      ]),
    ],
  );
}

Widget _dataTab(BuildContext context, SheetController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '排序和筛选', children: [
        RibbonButton(
          icon: Icons.arrow_upward,
          label: '升序',
          size: RibbonButtonSize.large,
          onTap: () => controller.sortSelection(ascending: true),
        ),
        RibbonButton(
          icon: Icons.arrow_downward,
          label: '降序',
          size: RibbonButtonSize.large,
          onTap: () => controller.sortSelection(ascending: false),
        ),
        RibbonButton(
          icon: Icons.filter_alt_outlined,
          label: '筛选',
          size: RibbonButtonSize.large,
          enabled: false,
          tooltip: '自动筛选为后续版本功能',
          onTap: () {},
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '数据工具', children: [
        RibbonButton(
          icon: Icons.content_copy,
          label: '向下填充',
          size: RibbonButtonSize.large,
          onTap: controller.fillDown,
        ),
        RibbonButton(
          icon: Icons.cleaning_services_outlined,
          label: '清除内容',
          size: RibbonButtonSize.large,
          onTap: controller.clearContents,
        ),
      ]),
    ],
  );
}

Widget _viewTab(BuildContext context, SheetController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '显示', children: [
        RibbonButton(
          icon: Icons.grid_on,
          label: '网格线',
          size: RibbonButtonSize.large,
          active: true,
          onTap: () {},
        ),
        RibbonButton(
          icon: Icons.ac_unit,
          label: '冻结窗格',
          size: RibbonButtonSize.large,
          active: controller.sheet.frozenRows > 0 || controller.sheet.frozenCols > 0,
          onTap: controller.toggleFreeze,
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
          label: '100%',
          size: RibbonButtonSize.large,
          onTap: () => controller.setZoom(1.0),
        ),
      ]),
    ],
  );
}

Future<void> _showFunctionDialog(BuildContext context, SheetController controller) async {
  const functions = <String, String>{
    'SUM': '求和：=SUM(number1, [number2], ...)',
    'AVERAGE': '平均值：=AVERAGE(number1, ...)',
    'COUNT': '计数：=COUNT(value1, ...)',
    'COUNTA': '非空计数：=COUNTA(value1, ...)',
    'MAX': '最大值：=MAX(number1, ...)',
    'MIN': '最小值：=MIN(number1, ...)',
    'IF': '条件判断：=IF(条件, 真值, 假值)',
    'ROUND': '四舍五入：=ROUND(number, num_digits)',
    'SUMIF': '条件求和：=SUMIF(区域, 条件, [求和区域])',
    'COUNTIF': '条件计数：=COUNTIF(区域, 条件)',
    'VLOOKUP': '纵向查找：=VLOOKUP(查找值, 表格, 列号, [近似匹配])',
    'TODAY': '今天日期：=TODAY()',
  };
  String selected = 'SUM';
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => FolioDialog(
        title: '插入函数',
        icon: Icons.functions,
        width: 480,
        child: SizedBox(
          height: 260,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 140,
                child: ListView(
                  children: functions.keys
                      .map((name) => ListTile(
                            dense: true,
                            selected: selected == name,
                            selectedTileColor: Wps.primarySoft,
                            title: Text(name, style: Wps.base(size: 12.5)),
                            onTap: () => setState(() => selected = name),
                          ))
                      .toList(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F9FC),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(selected, style: Wps.base(size: 13, weight: FontWeight.w600, color: Wps.primary)),
                      const SizedBox(height: 8),
                      Text(functions[selected]!, style: Wps.base(size: 12, color: Wps.textSecondary)),
                      const SizedBox(height: 12),
                      Text(
                        '确定后将在当前单元格插入该函数，并进入编辑状态。',
                        style: Wps.base(size: 11.5, color: Wps.textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          SecondaryButton(label: '取消', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 8),
          PrimaryButton(
            label: '插入',
            onTap: () {
              controller.commitFromFormulaBar('=$selected(');
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    ),
  );
}

List<String> _mergeUnique(List<String> base, String extra) {
  final list = List<String>.from(base);
  if (!list.contains(extra)) list.insert(0, extra);
  return list;
}
