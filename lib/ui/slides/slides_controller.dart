import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../model/slide/presentation.dart';

/// Impress module controller: slide navigation, shape selection and transform
/// commands.
class SlidesController extends ChangeNotifier {
  SlidesController(this.presentation) {
    presentation.addListener(_onModelChanged);
  }

  final Presentation presentation;

  String? selectedShapeId;
  String? editingShapeId;
  bool showNotes = true;
  bool presenting = false;

  Slide get slide => presentation.activeSlide;

  Set<String> _transformParties = <String>{};

  void _onModelChanged() => notifyListeners();

  SlideShape? get selectedShape {
    final id = selectedShapeId;
    if (id == null) return null;
    return slide.shapeById(id);
  }

  void selectSlide(int index) {
    if (index < 0 || index >= presentation.slides.length) return;
    presentation.selectedIndex = index;
    selectedShapeId = null;
    editingShapeId = null;
    presentation.notifyListeners();
  }

  void refresh() {
    notifyListeners();
  }

  void selectShape(String? id) {
    selectedShapeId = id;
    if (editingShapeId != null && editingShapeId != id) editingShapeId = null;
    notifyListeners();
  }

  void beginEditText(String id) {
    selectedShapeId = id;
    editingShapeId = id;
    notifyListeners();
  }

  void endEditText() {
    editingShapeId = null;
    notifyListeners();
  }

  void setShapeText(String id, String text) {
    final shape = slide.shapeById(id);
    if (shape == null || shape.text == text) return;
    presentation.pushUndo('编辑文本', coalesceMs: 1200);
    shape.text = text;
    shape.paragraphs = null;
    presentation.touch();
  }

  // ---------------------------------------------------------------------------
  // Slide operations
  // ---------------------------------------------------------------------------

  void addSlide(SlideLayout layout) {
    presentation.pushUndo('新建幻灯片');
    presentation.addSlide(layout);
  }

  void deleteSlide() {
    presentation.pushUndo('删除幻灯片');
    presentation.deleteSlide(presentation.selectedIndex);
  }

  void duplicateSlide() {
    presentation.pushUndo('复制幻灯片');
    presentation.duplicateSlide();
  }

  void moveSlide(int from, int to) {
    presentation.pushUndo('移动幻灯片');
    presentation.moveSlide(from, to);
  }

  // ---------------------------------------------------------------------------
  // Shape operations
  // ---------------------------------------------------------------------------

  void addShape(ShapeKind kind) {
    final shape = SlideShape(
      id: newShapeId(),
      kind: kind,
      x: presentation.width * 0.3,
      y: presentation.height * 0.32,
      width: kind == ShapeKind.line ? presentation.width * 0.3 : presentation.width * 0.25,
      height: kind == ShapeKind.line ? 2 : presentation.height * 0.22,
      fill: kind == ShapeKind.text || kind == ShapeKind.line ? null : presentation.accent,
      lineColor: kind == ShapeKind.text ? null : presentation.accent,
      color: kind == ShapeKind.text ? 0xFF1F2329 : 0xFFFFFFFF,
      fontSize: 24,
      text: kind == ShapeKind.text ? '文本框' : '',
    );
    presentation.pushUndo('插入形状');
    slide.shapes.add(shape);
    selectedShapeId = shape.id;
    presentation.touch();
  }

  void addTextBox() {
    final shape = SlideShape(
      id: newShapeId(),
      kind: ShapeKind.text,
      x: presentation.width * 0.12,
      y: presentation.height * 0.72,
      width: presentation.width * 0.5,
      height: 80,
      text: '双击编辑文本',
      fontSize: 22,
      color: 0xFF202124,
    );
    presentation.pushUndo('插入文本框');
    slide.shapes.add(shape);
    selectedShapeId = shape.id;
    presentation.touch();
  }

  void duplicateShape() {
    final shape = selectedShape;
    if (shape == null) return;
    presentation.pushUndo('复制形状');
    final copy = shape.copy(id: newShapeId())
      ..x = shape.x + 16
      ..y = shape.y + 16;
    slide.shapes.add(copy);
    selectedShapeId = copy.id;
    presentation.touch();
  }

  void deleteShape() {
    final id = selectedShapeId;
    if (id == null) return;
    presentation.pushUndo('删除形状');
    slide.shapes.removeWhere((s) => s.id == id);
    selectedShapeId = null;
    presentation.touch();
  }

  /// Called once when a drag starts so the whole gesture is one undo step.
  void beginTransform() {
    final id = selectedShapeId;
    if (id == null) return;
    if (_transformParties.add(id)) {
      presentation.pushUndo('调整位置');
    }
  }

  void endTransform() {
    _transformParties.clear();
  }

  void moveShape(double dx, double dy) {
    final shape = selectedShape;
    if (shape == null) return;
    shape.x += dx;
    shape.y += dy;
    presentation.touch(notify: false);
    notifyListeners();
  }

  void resizeShape(double dw, double dh) {
    final shape = selectedShape;
    if (shape == null) return;
    shape.width = math.max(24, shape.width + dw);
    shape.height = math.max(20, shape.height + dh);
    presentation.touch(notify: false);
    notifyListeners();
  }

  void bringToFront() {
    final id = selectedShapeId;
    if (id == null) return;
    presentation.pushUndo('置于顶层');
    final shape = slide.shapes.removeAt(slide.shapes.indexWhere((s) => s.id == id));
    slide.shapes.add(shape);
    presentation.touch();
  }

  void sendToBack() {
    final id = selectedShapeId;
    if (id == null) return;
    presentation.pushUndo('置于底层');
    final shape = slide.shapes.removeAt(slide.shapes.indexWhere((s) => s.id == id));
    slide.shapes.insert(0, shape);
    presentation.touch();
  }

  void updateShape(String label, void Function(SlideShape shape) action) {
    final shape = selectedShape;
    if (shape == null) return;
    presentation.pushUndo(label);
    action(shape);
    presentation.touch();
  }

  void toggleBold() => updateShape('加粗', (s) => s.bold = !s.bold);
  void toggleItalic() => updateShape('倾斜', (s) => s.italic = !s.italic);
  void toggleUnderline() => updateShape('下划线', (s) => s.underline = !s.underline);
  void setFontSize(double size) => updateShape('字号', (s) => s.fontSize = size);
  void setAlign(int align) => updateShape('对齐', (s) => s.align = align);
  void setColor(int? color) => updateShape('字体颜色', (s) => s.color = color ?? 0xFF1F2329);
  void setFill(int? color) => updateShape('填充', (s) => s.fill = color);
  void setLine(int? color) => updateShape('轮廓', (s) => s.lineColor = color);
  void toggleBullet() => updateShape('项目符号', (s) => s.bullet = !s.bullet);

  void setSlideBackground(int? color) {
    presentation.pushUndo('背景颜色');
    slide.background = color ?? 0xFFFFFFFF;
    presentation.touch();
  }

  void applyTheme(int color) {
    presentation.pushUndo('主题颜色');
    presentation.accent = color;
    for (final shape in slide.shapes) {
      if (shape.fill != null) shape.fill = color;
      if (shape.lineColor != null) shape.lineColor = color;
    }
    presentation.touch();
  }

  void setNotes(String notes) {
    presentation.pushUndo('备注', coalesceMs: 1200);
    slide.notes = notes;
    presentation.touch();
  }

  void undo() {
    presentation.undo();
    selectedShapeId = null;
    editingShapeId = null;
    notifyListeners();
  }

  void redo() {
    presentation.redo();
    selectedShapeId = null;
    editingShapeId = null;
    notifyListeners();
  }

  @override
  void dispose() {
    presentation.removeListener(_onModelChanged);
    super.dispose();
  }
}
