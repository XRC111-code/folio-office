import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/document.dart';
import '../../core/document_service.dart';
import '../../core/filter.dart';
import '../../core/io/platform_io.dart';
import '../common/ui_kit.dart';
import '../shell/chrome.dart';

/// Open dialog with recent files, a browser style directory list (desktop) and
/// a native picker fallback (web).
Future<void> showOpenDialog(BuildContext context, AppState state) async {
  await showDialog<void>(
    context: context,
    builder: (context) => _OpenDialog(state: state),
  );
}

class _OpenDialog extends StatefulWidget {
  const _OpenDialog({required this.state});

  final AppState state;

  @override
  State<_OpenDialog> createState() => _OpenDialogState();
}

class _OpenDialogState extends State<_OpenDialog> {
  late String _directory;
  late final TextEditingController _pathController;
  List<DirEntry> _entries = const [];
  String? _selectedPath;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _directory = PlatformIo.instance.defaultDirectory;
    _pathController = TextEditingController(text: _directory);
    _load();
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!PlatformIo.instance.supportsPaths) return;
    setState(() => _loading = true);
    final entries = await PlatformIo.instance.listDirectory(_directory);
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _openPath(String path) async {
    final file = await PlatformIo.instance.readPath(path);
    if (file == null) {
      if (mounted) widget.state.showToast('无法读取文件：$path', isError: true);
      return;
    }
    final doc = await widget.state.openFile(file.name, file.bytes, path: file.path);
    if (doc != null && mounted) Navigator.of(context).pop();
  }

  Future<void> _browse() async {
    final file = await PlatformIo.instance.pickFile(extensions: DocumentService.openableExtensions);
    if (file == null) return;
    final doc = await widget.state.openFile(file.name, file.bytes);
    if (doc != null && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final supportsPaths = PlatformIo.instance.supportsPaths;
    return FolioDialog(
      title: '打开文件',
      subtitle: supportsPaths ? 'OOXML、旧版 Office / WPS、CSV、TXT 等' : '浏览器环境：使用系统文件选择器',
      icon: Icons.folder_open_outlined,
      width: 820,
      child: SizedBox(
        height: 420,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 240,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('最近使用', style: Wps.base(size: 11.5, color: Wps.textTertiary)),
                  const SizedBox(height: 6),
                  Expanded(
                    child: widget.state.recent.isEmpty
                        ? Center(
                            child: Text('暂无最近文件',
                                style: Wps.base(size: 12, color: Wps.textTertiary)),
                          )
                        : ListView.builder(
                            itemCount: widget.state.recent.length,
                            itemBuilder: (context, index) {
                              final entry = widget.state.recent[index];
                              return ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                                leading: Icon(iconForKind(entry.kind), size: 16, color: colorForKind(entry.kind)),
                                title: Text(entry.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Wps.base(size: 12)),
                                subtitle: Text(
                                  '${entry.formatId.split('.').last.toUpperCase()} · ${formatBytes(entry.size)}',
                                  style: Wps.base(size: 10.5, color: Wps.textTertiary),
                                ),
                                onTap: () async {
                                  if (entry.path != null) {
                                    await _openPath(entry.path!);
                                  } else {
                                    widget.state.showToast('该文件需要从本机重新选择');
                                  }
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            const VerticalDivider(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (supportsPaths)
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 30,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            border: Border.all(color: Wps.borderStrong),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          alignment: Alignment.centerLeft,
                          child: TextField(
                            controller: _pathController,
                            style: Wps.base(size: 12),
                            decoration: const InputDecoration(
                              isCollapsed: true,
                              border: InputBorder.none,
                            ),
                            onSubmitted: (value) {
                              _directory = value;
                              _load();
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SecondaryButton(label: '转到', onTap: _load),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: supportsPaths
                        ? Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: Wps.border),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: _loading
                                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                                : ListView.builder(
                                    itemCount: _entries.length,
                                    itemBuilder: (context, index) {
                                      final entry = _entries[index];
                                      final selected = entry.path == _selectedPath;
                                      return InkWell(
                                        onTap: () => setState(() => _selectedPath = entry.path),
                                        onDoubleTap: () {
                                          if (entry.isDirectory) {
                                            _directory = entry.path;
                                            _pathController.text = entry.path;
                                            _load();
                                          } else {
                                            _openPath(entry.path);
                                          }
                                        },
                                        child: Container(
                                          color: selected ? Wps.primarySoft : Colors.transparent,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                          child: Row(
                                            children: [
                                              Icon(
                                                entry.isDirectory ? Icons.folder_outlined : Icons.description_outlined,
                                                size: 15,
                                                color: entry.isDirectory ? const Color(0xFFF2B44A) : Wps.textSecondary,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(entry.name,
                                                    style: Wps.base(size: 12),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          )
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.cloud_upload_outlined, size: 40, color: Wps.textTertiary),
                                const SizedBox(height: 10),
                                Text('浏览器无法直接访问本地目录',
                                    style: Wps.base(size: 12, color: Wps.textSecondary)),
                                const SizedBox(height: 4),
                                Text('请点击下方「从本机选择」按钮',
                                    style: Wps.base(size: 11.5, color: Wps.textTertiary)),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        SecondaryButton(label: '取消', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        SecondaryButton(label: '从本机选择', onTap: _browse),
        const SizedBox(width: 8),
        PrimaryButton(
          label: '打开',
          icon: Icons.folder_open,
          onTap: _selectedPath == null ? null : () => _openPath(_selectedPath!),
        ),
      ],
    );
  }
}

/// Save-as dialog: filename, format and destination.
Future<bool> showSaveDialog(
  BuildContext context,
  AppState state,
  OfficeDocument document, {
  bool saveAs = false,
  String? presetFormatId,
}) async {
  final formats = DocumentService.formatsFor(document.kind, forExport: true);
  if (formats.isEmpty) return false;
  var format = formats.firstWhere(
    (f) => f.id == (presetFormatId ?? document.formatId),
    orElse: () => DocumentService.defaultFormatFor(document.kind) ?? formats.first,
  );
  final nameController = TextEditingController(text: document.title);
  final dirController = TextEditingController(text: PlatformIo.instance.defaultDirectory);
  var busy = false;

  final result = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        return FolioDialog(
          title: saveAs ? '另存为' : '保存',
          subtitle: '选择文件格式与保存位置',
          icon: Icons.save_outlined,
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FieldRow(
                label: '文件名',
                width: 300,
                child: TextField(
                  controller: nameController,
                  autofocus: true,
                  style: Wps.base(size: 12.5),
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixText: '.${format.extension}',
                    suffixStyle: Wps.base(size: 12, color: Wps.textTertiary),
                  ),
                ),
              ),
              FieldRow(
                label: '文件类型',
                width: 300,
                child: RibbonComboLike(
                  value: '${format.name} (*.${format.extension})',
                  items: formats.map((f) => '${f.name} (*.${f.extension})').toList(),
                  onChanged: (value) {
                    final picked = formats.firstWhere(
                      (f) => '${f.name} (*.${f.extension})' == value,
                      orElse: () => format,
                    );
                    setState(() => format = picked);
                  },
                ),
              ),
              if (PlatformIo.instance.supportsPaths)
                FieldRow(
                  label: '保存位置',
                  width: 300,
                  child: TextField(
                    controller: dirController,
                    style: Wps.base(size: 12.5),
                    decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('浏览器环境将下载到默认下载目录',
                      style: Wps.base(size: 11.5, color: Wps.textTertiary)),
                ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F9FC),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '导出由 ${format.description} 过滤器完成，文件可直接在 WPS / Office / LibreOffice 中打开。',
                  style: Wps.base(size: 11.5, color: Wps.textSecondary),
                ),
              ),
            ],
          ),
          actions: [
            SecondaryButton(label: '取消', onTap: () => Navigator.of(context).pop(false)),
            const SizedBox(width: 8),
            PrimaryButton(
              label: busy ? '正在保存…' : '保存',
              icon: Icons.save,
              onTap: busy
                  ? null
                  : () async {
                      final rawName = nameController.text.trim().isEmpty ? '无标题' : nameController.text.trim();
                      final fileName = rawName.toLowerCase().endsWith('.${format.extension}')
                          ? rawName
                          : '$rawName.${format.extension}';
                      setState(() => busy = true);
                      try {
                        final bytes = await DocumentService.save(document, format);
                        if (PlatformIo.instance.supportsPaths) {
                          final dir = dirController.text.trim().isEmpty
                              ? PlatformIo.instance.defaultDirectory
                              : dirController.text.trim();
                          final path = await DocumentService.writeToPath('$dir/$fileName', bytes);
                          if (path == null) {
                            state.showToast('写入文件失败，请检查目录权限', isError: true);
                            setState(() => busy = false);
                            return;
                          }
                          document.path = path;
                          document.title = fileName.substring(0, fileName.length - format.extension.length - 1);
                          document.markSaved();
                          state.rememberSaved(document, fileName, bytes.length);
                        } else {
                          final savedName = await DocumentService.saveWithPicker(
                              fileName, bytes, format.mime);
                          if (savedName == null) {
                            state.showToast('已取消保存');
                            setState(() => busy = false);
                            return;
                          }
                          document.title = fileName.substring(0, fileName.length - format.extension.length - 1);
                          document.formatId = format.id;
                          document.markSaved();
                          state.rememberSaved(document, fileName, bytes.length);
                        }
                        state.showToast('已保存 $fileName');
                        Navigator.of(context).pop(true);
                      } catch (e) {
                        state.showToast('保存失败：$e', isError: true);
                        setState(() => busy = false);
                      }
                    },
            ),
          ],
        );
      },
    ),
  );
  return result ?? false;
}

/// A compact dropdown that matches the ribbon combo styling but works inside
/// dialogs (no ribbon context required).
class RibbonComboLike extends StatelessWidget {
  const RibbonComboLike({Key? key, required this.value, required this.items, required this.onChanged})
      : super(key: key);

  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: PopupMenuButton<String>(
        onSelected: onChanged,
        itemBuilder: (context) => items
            .map((item) => PopupMenuItem<String>(
                  value: item,
                  height: 32,
                  child: Text(item, style: Wps.base(size: 12.5)),
                ))
            .toList(),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            border: Border.all(color: Wps.borderStrong),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            children: [
              Expanded(child: Text(value, style: Wps.base(size: 12.5), overflow: TextOverflow.ellipsis)),
              const Icon(Icons.arrow_drop_down, size: 16, color: Wps.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
