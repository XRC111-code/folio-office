/// Unit conversion helpers.
///
/// The document model is stored in typographic units (points / twips) so that
/// round-tripping through OOXML is lossless, while the UI paints in logical
/// pixels. This mirrors LibreOffice's `MapUnit`/`Fraction` approach.
class Units {
  Units._();

  static const double pxPerInch = 96.0;
  static const double ptPerInch = 72.0;
  static const double twipsPerInch = 1440.0;
  static const double emuPerInch = 914400.0;
  static const double cmPerInch = 2.54;
  static const double mmPerInch = 25.4;

  static double twipsToPx(num twips) => twips / twipsPerInch * pxPerInch;
  static int pxToTwips(double px) => (px / pxPerInch * twipsPerInch).round();

  static double ptToPx(num pt) => pt / ptPerInch * pxPerInch;
  static double pxToPt(num px) => px / pxPerInch * ptPerInch;

  static double emuToPx(num emu) => emu / emuPerInch * pxPerInch;
  static int pxToEmu(num px) => (px / pxPerInch * emuPerInch).round();

  /// OOXML stores font sizes in half points.
  static double halfPointToPt(num halfPoints) => halfPoints / 2.0;
  static double halfPointToPx(num halfPoints) => ptToPx(halfPoints / 2.0);
  static int pxToHalfPoint(num px) => (pxToPt(px) * 2).round();

  static double cmToPx(num cm) => cm / cmPerInch * pxPerInch;
  static double pxToCm(num px) => px / pxPerInch * cmPerInch;

  static String formatLength(double px) {
    final cm = pxToCm(px);
    return '${cm.toStringAsFixed(2)} cm';
  }
}

enum PaperSize { a4, a5, b5, letter, legal }

enum PageOrientation { portrait, landscape }

/// Page geometry, expressed in points to match OOXML's `w:sectPr`/`a:pgSz`.
class PageSetup {
  PageSetup({
    this.paper = PaperSize.a4,
    this.orientation = PageOrientation.portrait,
    this.marginTopPt = 72,
    this.marginBottomPt = 72,
    this.marginLeftPt = 72,
    this.marginRightPt = 72,
    this.columns = 1,
    this.gutterPt = 0,
  });

  PaperSize paper;
  PageOrientation orientation;
  double marginTopPt;
  double marginBottomPt;
  double marginLeftPt;
  double marginRightPt;
  int columns;
  double gutterPt;

  static const Map<PaperSize, List<double>> _sizesPt = {
    PaperSize.a4: [595.3, 841.9],
    PaperSize.a5: [419.5, 595.3],
    PaperSize.b5: [498.9, 708.7],
    PaperSize.letter: [612, 792],
    PaperSize.legal: [612, 1008],
  };

  String get paperLabel {
    switch (paper) {
      case PaperSize.a4:
        return 'A4';
      case PaperSize.a5:
        return 'A5';
      case PaperSize.b5:
        return 'B5';
      case PaperSize.letter:
        return 'Letter';
      case PaperSize.legal:
        return 'Legal';
    }
  }

  double get widthPt {
    final base = _sizesPt[paper]!;
    return orientation == PageOrientation.portrait ? base[0] : base[1];
  }

  double get heightPt {
    final base = _sizesPt[paper]!;
    return orientation == PageOrientation.portrait ? base[1] : base[0];
  }

  double get widthPx => Units.ptToPx(widthPt);
  double get heightPx => Units.ptToPx(heightPt);
  double get contentWidthPx => widthPx - Units.ptToPx(marginLeftPt) - Units.ptToPx(marginRightPt);
  double get contentHeightPx =>
      heightPx - Units.ptToPx(marginTopPt) - Units.ptToPx(marginBottomPt);

  PageSetup copy() => PageSetup(
        paper: paper,
        orientation: orientation,
        marginTopPt: marginTopPt,
        marginBottomPt: marginBottomPt,
        marginLeftPt: marginLeftPt,
        marginRightPt: marginRightPt,
        columns: columns,
        gutterPt: gutterPt,
      );

  Map<String, dynamic> toJson() => {
        'paper': paper.index,
        'orientation': orientation.index,
        'mt': marginTopPt,
        'mb': marginBottomPt,
        'ml': marginLeftPt,
        'mr': marginRightPt,
        'cols': columns,
        'gutter': gutterPt,
      };

  static PageSetup fromJson(Map<String, dynamic>? json) {
    if (json == null) return PageSetup();
    return PageSetup(
      paper: PaperSize.values[(json['paper'] as int?) ?? 0],
      orientation: PageOrientation.values[(json['orientation'] as int?) ?? 0],
      marginTopPt: (json['mt'] as num?)?.toDouble() ?? 72,
      marginBottomPt: (json['mb'] as num?)?.toDouble() ?? 72,
      marginLeftPt: (json['ml'] as num?)?.toDouble() ?? 72,
      marginRightPt: (json['mr'] as num?)?.toDouble() ?? 72,
      columns: (json['cols'] as int?) ?? 1,
      gutterPt: (json['gutter'] as num?)?.toDouble() ?? 0,
    );
  }
}
