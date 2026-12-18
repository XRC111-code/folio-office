import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/document.dart';
import '../../model/sheet/workbook.dart';
import '../../model/text/text_document.dart';
import '../../model/slide/presentation.dart';
import '../common/ui_kit.dart';
import 'chrome.dart';

/// The start page shown when no document is open (WPS' 首页).
class StartCenter extends StatelessWidget {
  const StartCenter({
    Key? key,
    required this.state,
    required this.onNew,
    required this.onOpen,
  }) : super(key: key);

  final AppState state;
  final void Function(DocKind kind) onNew;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF4F6FA),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Banner(onNew: onNew, onOpen: onOpen),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('新建',
                      style: Wps.base(size: 15, weight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth < 620 ? 2 : 4;
                      final cardWidth =
                          (constraints.maxWidth - (columns - 1) * 14) / columns;
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          SizedBox(
                              width: cardWidth,
                              child: _NewCard(
                                icon: Icons.description_outlined,
                                color: colorForKind(DocKind.text),
                                title: '文字文档',
                                subtitle: '排版、标题、项目符号',
                                onTap: () => onNew(DocKind.text),
                              )),
                          SizedBox(
                              width: cardWidth,
                              child: _NewCard(
                                icon: Icons.table_chart_outlined,
                                color: colorForKind(DocKind.sheet),
                                title: '电子表格',
                                subtitle: '公式、样式、工作表',
                                onTap: () => onNew(DocKind.sheet),
                              )),
                          SizedBox(
                              width: cardWidth,
                              child: _NewCard(
                                icon: Icons.slideshow_outlined,
                                color: colorForKind(DocKind.slide),
                                title: '演示文稿',
                                subtitle: '形状、文本、放映',
                                onTap: () => onNew(DocKind.slide),
                              )),
                          SizedBox(
                              width: cardWidth,
                              child: _NewCard(
                                icon: Icons.folder_open_outlined,
                                color: const Color(0xFF6B7280),
                                title: '打开文件',
                                subtitle: 'docx / xlsx / pptx / doc / xls / ppt',
                                onTap: onOpen,
                              )),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 26),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final recent =
                          _RecentSection(state: state, onOpen: onOpen);
                      final samples = _SampleSection(state: state);
                      if (constraints.maxWidth < 760) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            recent,
                            const SizedBox(height: 24),
                            samples
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: recent),
                          const SizedBox(width: 20),
                          Expanded(flex: 2, child: samples),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.onNew, required this.onOpen});

  final void Function(DocKind kind) onNew;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 168),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF10346F), Color(0xFF1B6FF3), Color(0xFF1E9E8A)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: -60,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.06),
              ),
            ),
          ),
          Positioned(
            right: 140,
            bottom: -80,
            child: Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.05),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    const AppLogo(size: 30),
                    const SizedBox(width: 10),
                    Text('Folio Office',
                        style: Wps.base(
                            size: 22,
                            weight: FontWeight.w700,
                            color: Colors.white)),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('1.0',
                          style: Wps.base(size: 10.5, color: Colors.white)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Flutter 构建的跨平台办公套件 · WPS 风格界面 · LibreOffice / Univer 式文件与命令架构',
                  style: Wps.base(
                      size: 12.5, color: Colors.white.withOpacity(0.86)),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _BannerButton(
                        icon: Icons.note_add_outlined,
                        label: '新建文字文档',
                        onTap: () => onNew(DocKind.text)),
                    const SizedBox(width: 10),
                    _BannerButton(
                        icon: Icons.folder_open_outlined,
                        label: '打开文件',
                        onTap: onOpen),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BannerButton extends StatelessWidget {
  const _BannerButton(
      {required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: Wps.primary),
            const SizedBox(width: 7),
            Text(label,
                style: Wps.base(
                    size: 12.5, color: Wps.primary, weight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _NewCard extends StatefulWidget {
  const _NewCard({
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
  State<_NewCard> createState() => _NewCardState();
}

class _NewCardState extends State<_NewCard> {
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
          duration: const Duration(milliseconds: 120),
          height: 104,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color: _hover ? widget.color.withOpacity(0.5) : Wps.border),
            boxShadow: _hover
                ? [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 12,
                        offset: const Offset(0, 4))
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: widget.color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(widget.icon, size: 19, color: widget.color),
              ),
              const Spacer(),
              Text(widget.title,
                  style: Wps.base(size: 13.5, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(widget.subtitle,
                  style: Wps.base(size: 11, color: Wps.textTertiary)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentList extends StatelessWidget {
  const _RecentList({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    if (state.recent.isEmpty) {
      return Container(
        height: 140,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Wps.border),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.history, size: 28, color: Wps.textTertiary),
              const SizedBox(height: 8),
              Text('还没有最近打开的文件',
                  style: Wps.base(size: 12, color: Wps.textSecondary)),
              const SizedBox(height: 2),
              Text('打开 docx / xlsx / pptx / doc / xls / ppt 后会显示在这里',
                  style: Wps.base(size: 11, color: Wps.textTertiary)),
            ],
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Wps.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < state.recent.length && i < 6; i++)
            InkWell(
              onTap: () async {
                final entry = state.recent[i];
                if (entry.path != null) {
                  final file = await state.readPath(entry.path!);
                  if (file != null) {
                    await state.openFile(entry.title, file, path: entry.path);
                    return;
                  }
                }
                state.showToast('请通过「打开文件」重新选择该文件');
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Icon(iconForKind(state.recent[i].kind),
                        size: 18, color: colorForKind(state.recent[i].kind)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(state.recent[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Wps.base(size: 12.5)),
                          const SizedBox(height: 2),
                          Text(
                            '${state.recent[i].formatId.split('.').last.toUpperCase()} · ${formatBytes(state.recent[i].size)}',
                            style:
                                Wps.base(size: 10.5, color: Wps.textTertiary),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right,
                        size: 16, color: Wps.textTertiary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SampleCard extends StatelessWidget {
  const _SampleCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Wps.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: Wps.base(size: 12.5, weight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(description,
                      style: Wps.base(size: 10.5, color: Wps.textTertiary)),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward, size: 14, color: Wps.textTertiary),
          ],
        ),
      ),
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.keys, required this.action});

  final String keys;
  final String action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 96,
            padding: const EdgeInsets.symmetric(vertical: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Wps.border),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(keys,
                style: Wps.base(size: 10.5, color: Wps.textSecondary)),
          ),
          const SizedBox(width: 10),
          Text(action, style: Wps.base(size: 11.5, color: Wps.textSecondary)),
        ],
      ),
    );
  }
}

/// Left column of the landing page: recent documents.
class _RecentSection extends StatelessWidget {
  const _RecentSection({required this.state, required this.onOpen});

  final AppState state;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('最近文件', style: Wps.base(size: 15, weight: FontWeight.w600)),
            const Spacer(),
            TextButton(
              onPressed: onOpen,
              child:
                  Text('打开其他文件', style: Wps.base(size: 12, color: Wps.primary)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _RecentList(state: state),
      ],
    );
  }
}

/// Right column of the landing page: sample documents and shortcuts.
class _SampleSection extends StatelessWidget {
  const _SampleSection({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('示例文档', style: Wps.base(size: 15, weight: FontWeight.w600)),
        const SizedBox(height: 12),
        _SampleCard(
          title: '产品方案（文字）',
          description: '标题层级、项目符号与引用样式',
          icon: Icons.article_outlined,
          color: colorForKind(DocKind.text),
          onTap: () {
            final doc = TextDocument.sample();
            state.addDocument(doc);
          },
        ),
        const SizedBox(height: 10),
        _SampleCard(
          title: '季度经营分析（表格）',
          description: 'SUM 公式、数字格式与跨表引用',
          icon: Icons.insights_outlined,
          color: colorForKind(DocKind.sheet),
          onTap: () {
            state.addDocument(Workbook.sample());
          },
        ),
        const SizedBox(height: 10),
        _SampleCard(
          title: '产品发布（演示）',
          description: '标题页、要点页与放映模式',
          icon: Icons.co_present_outlined,
          color: colorForKind(DocKind.slide),
          onTap: () {
            state.addDocument(Presentation.sample());
          },
        ),
        const SizedBox(height: 22),
        Text('快捷键', style: Wps.base(size: 15, weight: FontWeight.w600)),
        const SizedBox(height: 10),
        const _ShortcutRow(keys: 'Ctrl + S', action: '保存当前文档'),
        const _ShortcutRow(keys: 'Ctrl + O', action: '打开文件'),
        const _ShortcutRow(keys: 'Ctrl + N', action: '新建文档'),
        const _ShortcutRow(keys: 'Ctrl + Z / Y', action: '撤销 / 重做'),
        const _ShortcutRow(keys: 'Ctrl + B / I / U', action: '加粗 / 倾斜 / 下划线'),
      ],
    );
  }
}
