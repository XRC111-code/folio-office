/// Formula tokenizer, AST and recursive-descent parser.
///
/// The grammar follows the spreadsheet formula language used by Excel / WPS /
/// LibreOffice Calc (a subset), which is also what Univer's formula engine
/// implements:
///
///   expr    := compare
///   compare := concat (('='|'<>'|'<'|'>'|'<='|'>=') concat)*
///   concat  := additive ('&' additive)*
///   additive:= term (('+'|'-') term)*
///   term    := power (('*'|'/') power)*
///   power   := unary ('^' power)?
///   unary   := ('-'|'+') unary | postfix
///   postfix := primary ('%')*
///   primary := number | string | ref | range | func '(' args ')' | '(' expr ')'
library formula_parser;

class FormulaError {
  const FormulaError(this.code);

  final String code;

  static const div0 = FormulaError('#DIV/0!');
  static const value = FormulaError('#VALUE!');
  static const ref = FormulaError('#REF!');
  static const name = FormulaError('#NAME?');
  static const num = FormulaError('#NUM!');
  static const na = FormulaError('#N/A');
  static const circular = FormulaError('#CIRC!');
  static const parse = FormulaError('#ERROR!');

  @override
  String toString() => code;

  @override
  bool operator ==(Object other) => other is FormulaError && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

abstract class FNode {}

class FNumber extends FNode {
  FNumber(this.value);
  final num value;
}

class FString extends FNode {
  FString(this.value);
  final String value;
}

class FBool extends FNode {
  FBool(this.value);
  final bool value;
}

class FErrorLit extends FNode {
  FErrorLit(this.error);
  final FormulaError error;
}

class FRef extends FNode {
  FRef(this.sheet, this.col, this.row, {this.absCol = false, this.absRow = false});
  final String? sheet;
  final int col;
  final int row;
  final bool absCol;
  final bool absRow;
}

class FRange extends FNode {
  FRange(this.sheet, this.col1, this.row1, this.col2, this.row2);
  final String? sheet;
  final int col1;
  final int row1;
  final int col2;
  final int row2;
}

class FUnary extends FNode {
  FUnary(this.op, this.operand);
  final String op;
  final FNode operand;
}

class FBinary extends FNode {
  FBinary(this.op, this.left, this.right);
  final String op;
  final FNode left;
  final FNode right;
}

class FPercent extends FNode {
  FPercent(this.operand);
  final FNode operand;
}

class FFunc extends FNode {
  FFunc(this.name, this.args);
  final String name;
  final List<FNode> args;
}

enum _TokType { number, string, ident, quoted, op, lparen, rparen, comma, colon, bang, eof }

class _Token {
  _Token(this.type, this.text, {this.number});
  final _TokType type;
  final String text;
  final num? number;
}

class _Lexer {
  _Lexer(this.source);
  final String source;
  int _pos = 0;

  static const _errorLiterals = ['#DIV/0!', '#VALUE!', '#REF!', '#NAME?', '#N/A', '#NUM!', '#NULL!', '#CIRC!'];

  List<_Token> tokenize() {
    final tokens = <_Token>[];
    while (_pos < source.length) {
      final ch = source[_pos];
      if (ch.trim().isEmpty) {
        _pos++;
        continue;
      }
      if (ch == '"') {
        tokens.add(_Token(_TokType.string, _readString('"')));
        continue;
      }
      if (ch == "'") {
        tokens.add(_Token(_TokType.quoted, _readString("'")));
        continue;
      }
      if (ch == '#') {
        final upper = source.substring(_pos).toUpperCase();
        String? matched;
        for (final e in _errorLiterals) {
          if (upper.startsWith(e)) {
            matched = e;
            break;
          }
        }
        matched ??= '#NAME?';
        tokens.add(_Token(_TokType.ident, matched));
        _pos += matched.length;
        continue;
      }
      if (_isDigit(ch) || (ch == '.' && _pos + 1 < source.length && _isDigit(source[_pos + 1]))) {
        tokens.add(_readNumber());
        continue;
      }
      if (_isIdentStart(ch)) {
        tokens.add(_readIdent());
        continue;
      }
      if (ch == '(') {
        tokens.add(_Token(_TokType.lparen, ch));
        _pos++;
        continue;
      }
      if (ch == ')') {
        tokens.add(_Token(_TokType.rparen, ch));
        _pos++;
        continue;
      }
      if (ch == ',') {
        tokens.add(_Token(_TokType.comma, ch));
        _pos++;
        continue;
      }
      if (ch == ':') {
        tokens.add(_Token(_TokType.colon, ch));
        _pos++;
        continue;
      }
      if (ch == '!') {
        tokens.add(_Token(_TokType.bang, ch));
        _pos++;
        continue;
      }
      final two = _pos + 1 < source.length ? source.substring(_pos, _pos + 2) : '';
      if (two == '<=' || two == '>=' || two == '<>' || two == '==') {
        tokens.add(_Token(_TokType.op, two == '==' ? '=' : two));
        _pos += 2;
        continue;
      }
      const singles = '+-*/^&=<>%';
      if (singles.contains(ch)) {
        tokens.add(_Token(_TokType.op, ch));
        _pos++;
        continue;
      }
      // Unknown character: skip to keep the parser resilient.
      _pos++;
    }
    tokens.add(_Token(_TokType.eof, ''));
    return tokens;
  }

  bool _isDigit(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;

  bool _isIdentStart(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || c == r'$' || c == '_' || code > 127;
  }

  bool _isIdentPart(String c) {
    final code = c.codeUnitAt(0);
    return _isIdentStart(c) || _isDigit(c) || c == '.' || c == r'$';
  }

  String _readString(String quote) {
    final buffer = StringBuffer();
    _pos++; // opening quote
    while (_pos < source.length) {
      final ch = source[_pos];
      if (ch == quote) {
        if (_pos + 1 < source.length && source[_pos + 1] == quote) {
          buffer.write(quote);
          _pos += 2;
          continue;
        }
        _pos++;
        break;
      }
      buffer.write(ch);
      _pos++;
    }
    return buffer.toString();
  }

  _Token _readNumber() {
    final start = _pos;
    while (_pos < source.length && (_isDigit(source[_pos]) || source[_pos] == '.')) {
      _pos++;
    }
    if (_pos < source.length && (source[_pos] == 'e' || source[_pos] == 'E')) {
      final save = _pos;
      _pos++;
      if (_pos < source.length && (source[_pos] == '+' || source[_pos] == '-')) _pos++;
      if (_pos < source.length && _isDigit(source[_pos])) {
        while (_pos < source.length && _isDigit(source[_pos])) {
          _pos++;
        }
      } else {
        _pos = save;
      }
    }
    final text = source.substring(start, _pos);
    return _Token(_TokType.number, text, number: num.tryParse(text) ?? 0);
  }

  _Token _readIdent() {
    final start = _pos;
    while (_pos < source.length && _isIdentPart(source[_pos])) {
      _pos++;
    }
    return _Token(_TokType.ident, source.substring(start, _pos));
  }
}

class FormulaParser {
  FormulaParser(this.source) : _tokens = _Lexer(source).tokenize();

  final String source;
  final List<_Token> _tokens;
  int _index = 0;

  static final RegExp _refPattern = RegExp(r'^\$?([A-Za-z]{1,3})\$?(\d{1,7})$');

  FNode parse() {
    final node = _parseCompare();
    return node;
  }

  _Token get _current => _tokens[_index];

  bool _isOp(String op) => _current.type == _TokType.op && _current.text == op;

  void _advance() {
    if (_index < _tokens.length - 1) _index++;
  }

  FNode _parseCompare() {
    var left = _parseConcat();
    while (_current.type == _TokType.op &&
        ['=', '<>', '<', '>', '<=', '>='].contains(_current.text)) {
      final op = _current.text;
      _advance();
      final right = _parseConcat();
      left = FBinary(op, left, right);
    }
    return left;
  }

  FNode _parseConcat() {
    var left = _parseAdditive();
    while (_isOp('&')) {
      _advance();
      left = FBinary('&', left, _parseAdditive());
    }
    return left;
  }

  FNode _parseAdditive() {
    var left = _parseTerm();
    while (_isOp('+') || _isOp('-')) {
      final op = _current.text;
      _advance();
      left = FBinary(op, left, _parseTerm());
    }
    return left;
  }

  FNode _parseTerm() {
    var left = _parsePower();
    while (_isOp('*') || _isOp('/')) {
      final op = _current.text;
      _advance();
      left = FBinary(op, left, _parsePower());
    }
    return left;
  }

  FNode _parsePower() {
    final left = _parseUnary();
    if (_isOp('^')) {
      _advance();
      return FBinary('^', left, _parsePower());
    }
    return left;
  }

  FNode _parseUnary() {
    if (_isOp('-') || _isOp('+')) {
      final op = _current.text;
      _advance();
      return FUnary(op, _parseUnary());
    }
    return _parsePostfix();
  }

  FNode _parsePostfix() {
    var node = _parsePrimary();
    while (_isOp('%')) {
      _advance();
      node = FPercent(node);
    }
    return node;
  }

  FNode _parsePrimary() {
    final token = _current;
    switch (token.type) {
      case _TokType.number:
        _advance();
        return FNumber(token.number ?? 0);
      case _TokType.string:
        _advance();
        return FString(token.text);
      case _TokType.quoted:
        // Quoted sheet name, must be followed by '!'
        _advance();
        if (_current.type == _TokType.bang) {
          _advance();
          return _parseRefOrRange(token.text);
        }
        return FString(token.text);
      case _TokType.ident:
        _advance();
        if (_current.type == _TokType.lparen) {
          return _parseFunction(token.text);
        }
        if (_current.type == _TokType.bang) {
          _advance();
          return _parseRefOrRange(token.text);
        }
        final upper = token.text.toUpperCase();
        if (upper == 'TRUE') return FBool(true);
        if (upper == 'FALSE') return FBool(false);
        if (token.text.startsWith('#')) return FErrorLit(FormulaError(token.text));
        if (_refPattern.hasMatch(token.text)) {
          if (_current.type == _TokType.colon) {
            _advance();
            final second = _current;
            if (second.type == _TokType.ident && _refPattern.hasMatch(second.text)) {
              _advance();
              return _buildRange(token.text, second.text, null);
            }
          }
          return _buildRef(token.text, null);
        }
        // Unquoted sheet name followed by a reference is not valid without '!'.
        return FErrorLit(FormulaError.name);
      case _TokType.lparen:
        _advance();
        final inner = _parseCompare();
        if (_current.type == _TokType.rparen) _advance();
        return inner;
      case _TokType.op:
        if (token.text == '-' || token.text == '+') {
          _advance();
          return FUnary(token.text, _parseUnary());
        }
        _advance();
        return FErrorLit(FormulaError.parse);
      default:
        _advance();
        return FErrorLit(FormulaError.parse);
    }
  }

  FNode _parseFunction(String name) {
    _advance(); // '('
    final args = <FNode>[];
    if (_current.type != _TokType.rparen) {
      while (true) {
        args.add(_parseCompare());
        if (_current.type == _TokType.comma) {
          _advance();
          continue;
        }
        break;
      }
    }
    if (_current.type == _TokType.rparen) _advance();
    return FFunc(name.toUpperCase(), args);
  }

  FNode _parseRefOrRange(String? sheet) {
    final token = _current;
    if (token.type != _TokType.ident) {
      return FErrorLit(FormulaError.ref);
    }
    _advance();
    if (_current.type == _TokType.colon) {
      _advance();
      final second = _current;
      if (second.type == _TokType.ident) {
        _advance();
        return _buildRange(token.text, second.text, sheet);
      }
      return FErrorLit(FormulaError.ref);
    }
    return _buildRef(token.text, sheet);
  }

  FNode _buildRef(String text, String? sheet) {
    final match = _refPattern.firstMatch(text);
    if (match == null) return FErrorLit(FormulaError.ref);
    final colName = match.group(1)!.toUpperCase();
    final rowNumber = int.parse(match.group(2)!);
    var col = 0;
    for (var i = 0; i < colName.length; i++) {
      col = col * 26 + (colName.codeUnitAt(i) - 64);
    }
    return FRef(
      sheet,
      col - 1,
      rowNumber - 1,
      absCol: text.startsWith(r'$'),
      absRow: text.contains(RegExp(r'\$\d')),
    );
  }

  FNode _buildRange(String first, String second, String? sheet) {
    final a = _buildRef(first, sheet);
    final b = _buildRef(second, sheet);
    if (a is FRef && b is FRef) {
      return FRange(
        sheet,
        a.col < b.col ? a.col : b.col,
        a.row < b.row ? a.row : b.row,
        a.col > b.col ? a.col : b.col,
        a.row > b.row ? a.row : b.row,
      );
    }
    return FErrorLit(FormulaError.ref);
  }
}
