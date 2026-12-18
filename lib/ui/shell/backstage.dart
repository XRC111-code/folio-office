import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/document.dart';
import '../../core/document_service.dart';
import '../common/ui_kit.dart';
import 'chrome.dart';

/// The "文件" backstage: document info, create/open/save/export panels.
class Backstage extends StatefulWidget {
  const Backstage({
    Key? key,
    required this.state,
    required this.onClose,
    required this.onNew,
    required this.onOpen,
    required this.onSave,
    required this.onSaveAs,
    required this.onExport,
  }) : super(key: key);

  final AppState state;
  final VoidCallback onClose;
  final void Function(DocKind kind) onNew;
  final VoidCallback onOpen;
  final VoidCallback onSave;
  final VoidCallback onSaveAs;
  final ValueChanged<String> onExport;

  @override
  State<Backstage> createState() => _BackstageState();
}

class _BackstageState extends State<Backstage> {
  int _selected = 0;

  static const _items = <String>['信息', '新建', '打开', '保存', '另存为', '导出', '关于'];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 208,
            color: const Color(0xFFF7F9FC),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
                  child: Row(
                    children: [
                      const AppLogo(size: 26),
                      const SizedBox(width: 9),
                      Text('Folio Office',
                          style: Wps.base(size: 14, weight: FontWeight.w700)),
                    ],
                  ),
                ),
                for (var i = 0; i < _items.length; i++)
                  InkWell(
                    onTap: () {
                      if (_items[i] == '保存') {
                        widget.onSave();
                        widget.onClose();
                        return;
                      }
                      if (_items[i] == '另存为') {
                        widget.onSaveAs();
                        widget.onClose();
                        return;
                      }
                      if (_items[i] == '打开') {
                        widget.onOpen();
                        return;
                      }
                      setState(() => _selected = i);
                    },
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      decoration: BoxDecoration(
                        color:
                            _selected == i ? Colors.white : Colors.transparent,
                        border: Border(
                          left: BorderSide(
                            color: _selected == i
                                ? Wps.primary
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _items[i],
                        style: Wps.base(
                          size: 13,
                          color: _selected == i ? Wps.primary : Wps.text,
                          weight: _selected == i
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: InkWell(
                    onTap: widget.onClose,
                    child: Row(
                      children: [
                        const Icon(Icons.arrow_back,
                            size: 14, color: Wps.textSecondary),
                        const SizedBox(width: 6),
                        Text('返回文档',
                            style:
                                Wps.base(size: 12, color: Wps.textSecondary)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(40, 32, 40, 32),
              child: _content(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content() {
    final doc = widget.state.activeDocument;
    switch (_items[_selected]) {
      case '新建':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('新建文档', style: Wps.base(size: 20, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('选择一种模块开始工作',
                style: Wps.base(size: 12, color: Wps.textTertiary)),
            const SizedBox(height: 22),
            Row(
              children: [
                _NewTile(
                  icon: Icons.description_outlined,
                  color: colorForKind(DocKind.text),
                  title: '文字文档',
                  subtitle: '排版与富文本编辑',
                  onTap: () => widget.onNew(DocKind.text),
                ),
                const SizedBox(width: 16),
                _NewTile(
                  icon: Icons.table_chart_outlined,
                  color: colorForKind(DocKind.sheet),
                  title: '电子表格',
                  subtitle: '公式与数据分析',
                  onTap: () => widget.onNew(DocKind.sheet),
                ),
                const SizedBox(width: 16),
                _NewTile(
                  icon: Icons.slideshow_outlined,
                  color: colorForKind(DocKind.slide),
                  title: '演示文稿',
                  subtitle: '幻灯片与放映',
                  onTap: () => widget.onNew(DocKind.slide),
                ),
              ],
            ),
          ],
        );
      case '打开':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('打开文件', style: Wps.base(size: 20, weight: FontWeight.w600)),
            const SizedBox(height: 16),
            PrimaryButton(
                label: '浏览文件…', icon: Icons.folder_open, onTap: widget.onOpen),
            const SizedBox(height: 24),
            Text('最近使用', style: Wps.base(size: 13, weight: FontWeight.w600)),
            const SizedBox(height: 10),
            if (widget.state.recent.isEmpty)
              Text('暂无最近文件', style: Wps.base(size: 12, color: Wps.textTertiary))
            else
              for (final entry in widget.state.recent)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Wps.border),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(iconForKind(entry.kind),
                          size: 16, color: colorForKind(entry.kind)),
                      const SizedBox(width: 10),
                      Expanded(
                          child:
                              Text(entry.title, style: Wps.base(size: 12.5))),
                      Text(formatBytes(entry.size),
                          style: Wps.base(size: 11, color: Wps.textTertiary)),
                    ],
                  ),
                ),
          ],
        );
      case '导出':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导出', style: Wps.base(size: 20, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('通过内置过滤器导出为其他格式',
                style: Wps.base(size: 12, color: Wps.textTertiary)),
            const SizedBox(height: 20),
            if (doc == null)
              Text('请先打开一个文档',
                  style: Wps.base(size: 12, color: Wps.textTertiary))
            else
              for (final format
                  in DocumentService.formatsFor(doc.kind, forExport: true))
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: Wps.border),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Wps.primarySoft,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(format.extensionUpper,
                            style: Wps.base(
                                size: 10.5,
                                color: Wps.primary,
                                weight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(format.name, style: Wps.base(size: 12.5)),
                            Text(format.description,
                                style: Wps.base(
                                    size: 11, color: Wps.textTertiary)),
                          ],
                        ),
                      ),
                      SecondaryButton(
                          label: '导出', onTap: () => widget.onExport(format.id)),
                    ],
                  ),
                ),
          ],
        );
      case '关于':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('关于 Folio Office',
                style: Wps.base(size: 20, weight: FontWeight.w600)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F9FC),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const AppLogo(size: 34),
                    const SizedBox(width: 12),
                    Text('Folio Office 1.0',
                        style: Wps.base(size: 16, weight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 14),
                  Text(
                    '一套基于 Flutter 构建的跨平台办公套件。界面参照 WPS 的标签式功能区与多文档工作区；'
                    '文件处理层采用 LibreOffice 的过滤器架构（导入/导出过滤器注册 + OPC 包解析），'
                    '表格模块的命令与公式模型参考 Univer 的实现方式。',
                    style: Wps.base(size: 12.5, color: Wps.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  _kv('运行时', 'Flutter 3.0 · Dart 2.17'),
                  _kv('支持格式', 'docx / xlsx / pptx / doc / xls / ppt / wps / et / dps / csv / txt / html / folio'),
                  _kv('撤销模型', '文档级快照栈，支持合并连续输入'),
                  _kv('渲染', 'CustomPainter 网格 + 分页文本排版'),
                  _kv('界面字体', 'HarmonyOS Sans SC'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'HarmonyOS Sans 字体版权归华为终端有限公司所有，按《HarmonyOS Sans Fonts License Agreement》'
              '随本软件分发，未作任何修改。许可全文见 assets/fonts/HarmonyOS_Sans_LICENSE.txt。',
              style: Wps.base(size: 11.5, color: Wps.textTertiary),
            ),
          ],
        );
      case '信息':
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('文档信息', style: Wps.base(size: 20, weight: FontWeight.w600)),
            const SizedBox(height: 16),
            if (doc == null)
              Text('当前没有打开的文档',
                  style: Wps.base(size: 12, color: Wps.textTertiary))
            else
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F9FC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(iconForKind(doc.kind),
                            size: 22, color: colorForKind(doc.kind)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(doc.title,
                              style:
                                  Wps.base(size: 15, weight: FontWeight.w600)),
                        ),
                        if (doc.dirty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF4E5),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('未保存',
                                style: Wps.base(
                                    size: 10.5, color: Wps.accentOrange)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _kv('存储位置', doc.path ?? '尚未保存到磁盘'),
                    _kv('文档类型', doc.kind.moduleName),
                    _kv('统计', doc.statistics),
                    _kv('页面', '${doc.pageCount}'),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        PrimaryButton(
                            label: '保存',
                            icon: Icons.save,
                            onTap: widget.onSave),
                        const SizedBox(width: 10),
                        SecondaryButton(label: '另存为', onTap: widget.onSaveAs),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        );
    }
  }

  Widget _kv(String key, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child:
                Text(key, style: Wps.base(size: 11.5, color: Wps.textTertiary)),
          ),
          Expanded(child: Text(value, style: Wps.base(size: 12))),
        ],
      ),
    );
  }
}

class _NewTile extends StatefulWidget {
  const _NewTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  State<_NewTile> createState() => _NewTileState();
}

class _NewTileState extends State<_NewTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            height: 140,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _hover ? widget.color : Wps.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(widget.icon, size: 26, color: widget.color),
                const Spacer(),
                Text(widget.title,
                    style: Wps.base(size: 13.5, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(widget.subtitle,
                    style: Wps.base(size: 11, color: Wps.textTertiary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
