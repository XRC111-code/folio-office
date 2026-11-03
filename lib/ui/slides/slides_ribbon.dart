import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../model/slide/presentation.dart';
import '../common/ui_kit.dart';
import '../shell/ribbon_bar.dart';
import 'slides_controller.dart';
import 'slides_view.dart';

List<RibbonTabSpec> slidesRibbonTabs(SlidesController controller) {
  return <RibbonTabSpec>[
    RibbonTabSpec(
      label: '开始',
      builder: (context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => _homeTab(context, controller),
      ),
    ),
    RibbonTabSpec(label: '插入', builder: (context) => _insertTab(context, controller)),
    RibbonTabSpec(label: '设计', builder: (context) => _designTab(context, controller)),
    RibbonTabSpec(label: '视图', builder: (context) => _viewTab(context, controller)),
  ];
}

Widget _homeTab(BuildContext context, SlidesController controller) {
  final shape = controller.selectedShape;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '剪贴板', children: [
        RibbonButton(
          icon: Icons.content_paste,
          label: '粘贴',
          size: RibbonButtonSize.large,
          enabled: false,
          tooltip: '形状粘贴为后续功能',
          onTap: () {},
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RibbonButton(icon: Icons.content_copy, label: '复制', tooltip: '复制形状', onTap: controller.duplicateShape),
            RibbonButton(icon: Icons.delete_outline, label: '删除', tooltip: '删除形状', onTap: controller.deleteShape),
          ],
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '字体', minWidth: 260, children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RibbonCombo(
              value: '${shape?.fontSize.toInt() ?? 24}',
              items: const ['12', '14', '16', '18', '20', '24', '28', '32', '36', '40', '48', '54', '66', '80'],
              width: 70,
              onChanged: (value) {
                final parsed = double.tryParse(value);
                if (parsed != null) controller.setFontSize(parsed);
              },
            ),
            const SizedBox(height: 4),
            Row(children: [
              RibbonButton(
                icon: Icons.format_bold,
                label: '加粗',
                tooltip: '加粗',
                active: shape?.bold ?? false,
                onTap: controller.toggleBold,
              ),
              RibbonButton(
                icon: Icons.format_italic,
                label: '倾斜',
                tooltip: '倾斜',
                active: shape?.italic ?? false,
                onTap: controller.toggleItalic,
              ),
              RibbonButton(
                icon: Icons.format_underline,
                label: '下划线',
                tooltip: '下划线',
                active: shape?.underline ?? false,
                onTap: controller.toggleUnderline,
              ),
              RibbonColorButton(
                icon: Icons.format_color_text,
                label: '字体颜色',
                color: shape?.color,
                onPick: controller.setColor,
              ),
            ]),
          ],
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '段落', children: [
        Row(children: [
          for (var i = 0; i < 3; i++)
            RibbonButton(
              icon: [Icons.format_align_left, Icons.format_align_center, Icons.format_align_right][i],
              label: ['左对齐', '居中', '右对齐'][i],
              tooltip: ['左对齐', '居中', '右对齐'][i],
              active: (shape?.align ?? 0) == i,
              onTap: () => controller.setAlign(i),
            ),
          RibbonButton(
            icon: Icons.format_list_bulleted,
            label: '项目符号',
            tooltip: '项目符号',
            active: shape?.bullet ?? false,
            onTap: controller.toggleBullet,
          ),
        ]),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '形状', children: [
        RibbonButton(
          icon: Icons.crop_square,
          label: '矩形',
          size: RibbonButtonSize.large,
          onTap: () => controller.addShape(ShapeKind.rectangle),
        ),
        RibbonButton(
          icon: Icons.rounded_corner,
          label: '圆角矩形',
          size: RibbonButtonSize.large,
          onTap: () => controller.addShape(ShapeKind.roundRect),
        ),
        RibbonButton(
          icon: Icons.circle_outlined,
          label: '椭圆',
          size: RibbonButtonSize.large,
          onTap: () => controller.addShape(ShapeKind.ellipse),
        ),
        RibbonButton(
          icon: Icons.horizontal_rule,
          label: '直线',
          size: RibbonButtonSize.large,
          onTap: () => controller.addShape(ShapeKind.line),
        ),
        RibbonButton(
          icon: Icons.text_fields,
          label: '文本框',
          size: RibbonButtonSize.large,
          onTap: controller.addTextBox,
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '排列', children: [
        RibbonButton(icon: Icons.flip_to_front, label: '置于顶层', tooltip: '置于顶层', onTap: controller.bringToFront),
        RibbonButton(icon: Icons.flip_to_back, label: '置于底层', tooltip: '置于底层', onTap: controller.sendToBack),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '幻灯片', children: [
        RibbonButton(
          icon: Icons.add_to_photos_outlined,
          label: '新建幻灯片',
          size: RibbonButtonSize.large,
          onTap: () => controller.addSlide(SlideLayout.titleContent),
        ),
        RibbonButton(
          icon: Icons.copy_all_outlined,
          label: '复制幻灯片',
          size: RibbonButtonSize.large,
          onTap: controller.duplicateSlide,
        ),
        RibbonButton(
          icon: Icons.delete_outline,
          label: '删除幻灯片',
          size: RibbonButtonSize.large,
          onTap: controller.deleteSlide,
        ),
      ]),
    ],
  );
}

Widget _insertTab(BuildContext context, SlidesController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '幻灯片', children: [
        PopupMenuButton<SlideLayout>(
          tooltip: '选择版式',
          onSelected: controller.addSlide,
          itemBuilder: (context) => SlideLayout.values
              .map((layout) => PopupMenuItem<SlideLayout>(
                    value: layout,
                    height: 32,
                    child: Text(layout.label, style: Wps.base(size: 12.5)),
                  ))
              .toList(),
          child: const _BigButton(icon: Icons.dashboard_customize_outlined, label: '新建幻灯片'),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '插图', children: [
        RibbonButton(
          icon: Icons.image_outlined,
          label: '图片',
          size: RibbonButtonSize.large,
          enabled: false,
          tooltip: '图片为后续版本功能',
          onTap: () {},
        ),
        RibbonButton(
          icon: Icons.table_chart_outlined,
          label: '表格',
          size: RibbonButtonSize.large,
          enabled: false,
          onTap: () {},
        ),
        RibbonButton(
          icon: Icons.text_fields,
          label: '文本框',
          size: RibbonButtonSize.large,
          onTap: controller.addTextBox,
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '形状', children: [
        RibbonButton(
          icon: Icons.crop_square,
          label: '矩形',
          size: RibbonButtonSize.large,
          onTap: () => controller.addShape(ShapeKind.rectangle),
        ),
        RibbonButton(
          icon: Icons.circle_outlined,
          label: '椭圆',
          size: RibbonButtonSize.large,
          onTap: () => controller.addShape(ShapeKind.ellipse),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '文本', children: [
        RibbonButton(
          icon: Icons.horizontal_rule,
          label: '分隔线',
          size: RibbonButtonSize.large,
          onTap: () => controller.addShape(ShapeKind.line),
        ),
      ]),
    ],
  );
}

Widget _designTab(BuildContext context, SlidesController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '主题颜色', children: [
        for (final color in Presentation.palette.take(6))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
            child: GestureDetector(
              onTap: () => controller.applyTheme(color),
              child: Container(
                width: 30,
                height: 46,
                decoration: BoxDecoration(
                  color: Color(color),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Wps.borderStrong),
                ),
              ),
            ),
          ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '背景', children: [
        RibbonColorButton(
          icon: Icons.format_color_fill,
          label: '背景颜色',
          color: controller.slide.background,
          onPick: controller.setSlideBackground,
        ),
        RibbonButton(
          icon: Icons.auto_awesome,
          label: '重置背景',
          size: RibbonButtonSize.large,
          onTap: () => controller.setSlideBackground(0xFFFFFFFF),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '版式', children: [
        RibbonCombo(
          value: controller.slide.layout.label,
          items: SlideLayout.values.map((e) => e.label).toList(),
          width: 120,
          onChanged: (value) {
            final layout = SlideLayout.values.firstWhere((e) => e.label == value);
            controller.addSlide(layout);
          },
        ),
      ]),
    ],
  );
}

Widget _viewTab(BuildContext context, SlidesController controller) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RibbonGroup(label: '演示', children: [
        RibbonButton(
          icon: Icons.play_circle_outline,
          label: '从头开始',
          size: RibbonButtonSize.large,
          onTap: () {
            controller.selectSlide(0);
            showPresentation(context, controller);
          },
        ),
        RibbonButton(
          icon: Icons.play_arrow,
          label: '从当前页',
          size: RibbonButtonSize.large,
          onTap: () => showPresentation(context, controller),
        ),
      ]),
      const RibbonDividerGap(),
      RibbonGroup(label: '显示', children: [
        RibbonButton(
          icon: Icons.notes,
          label: '备注',
          size: RibbonButtonSize.large,
          active: controller.showNotes,
          onTap: () {
            controller.showNotes = !controller.showNotes;
            controller.refresh();
          },
        ),
      ]),
    ],
  );
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      height: 62,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22, color: Wps.textSecondary),
          const SizedBox(height: 4),
          Text(label, style: Wps.base(size: 11)),
        ],
      ),
    );
  }
}
