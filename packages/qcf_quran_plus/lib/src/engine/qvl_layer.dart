// The letter layer of a page (QVL1), decoded in plain Dart.
//
// The layer says, for every word of a page, which page outlines draw which
// letter. Where one outline joins several letters it holds the cut pieces, one
// per letter. The format is specified in quran-ws/quran-engine `docs/FORMAT.md`
// ("QVL1: the letter layer of one page") and decoded there in Rust; this file
// follows `crates/qvp-format/src/letters.rs` and `letters/pieces.rs`.
//
// Letter division by DigitalKhatt medinamushafanalyzer (commit 056191f),
// MIT licence. https://github.com/DigitalKhatt/medinamushafanalyzer
//
// All arithmetic fits 53 bits, so it is exact on the web too. Nothing here
// uses 64-bit shifts.
import 'dart:typed_data';

import 'qvp_page.dart';

/// Thrown for a layer that is damaged or does not belong to its page.
class QvlFormatException implements Exception {
  /// Creates a [QvlFormatException].
  const QvlFormatException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => 'QvlFormatException: $message';
}

/// One outline of a letter: a page outline or a cut piece.
class QvlMember {
  /// Creates a [QvlMember].
  const QvlMember(this.isPiece, this.index, this.isBody);

  /// True when [index] is a piece, false for a page path.
  final bool isPiece;

  /// Page path index, or index into [QvlLayer.pieces].
  final int index;

  /// True for the ink of the letter's body, false for a mark of it.
  final bool isBody;
}

/// A letter of a word.
class QvlLetter {
  /// Creates a [QvlLetter].
  const QvlLetter(this.word, this.text, this.members);

  /// Word index on the page.
  final int word;

  /// The letter's character (code point).
  final int text;

  /// Its outlines.
  final List<QvlMember> members;
}

/// A part of a page outline that draws one letter.
class QvlPiece {
  /// Creates a [QvlPiece].
  const QvlPiece(this.source, this.outline);

  /// Page path this piece is cut from.
  final int source;

  /// The piece, in page units.
  final QvpOutline outline;
}

/// The decoded letter layer of one page.
class QvlLayer {
  /// Creates a [QvlLayer].
  const QvlLayer(this.letters, this.pieces, this.wordLetters);

  /// Every letter, in word order.
  final List<QvlLetter> letters;

  /// Every cut piece.
  final List<QvlPiece> pieces;

  /// Per page word: indices into [letters], in spelling order.
  final Map<int, List<int>> wordLetters;

  /// Decodes [bytes] for [page]. Throws [QvlFormatException] when they do not
  /// fit together.
  static QvlLayer decode(Uint8List bytes, QvpPage page) =>
      _Decoder(bytes, page).run();
}

// ───────────────────────────── internals ─────────────────────────────

const int _coordLimit = 1 << 20;
const int _frac = 14;
const int _uBits = 16;
const int _maxRegistry = 256;
const int _maxPieceCommands = 512;

int _sar(int v, int n) => (v / (1 << n)).floor();

int _key(int x, int y) =>
    (x + _coordLimit) * (2 * _coordLimit) + (y + _coordLimit);

class _Draw {
  _Draw(this.deg, this.x0, this.y0, this.x1, this.y1, this.x2, this.y2);
  _Draw.line(int x, int y) : this(1, x, y, 0, 0, 0, 0);
  final int deg;
  final int x0, y0, x1, y1, x2, y2;
  int get ex => deg == 1 ? x0 : (deg == 2 ? x1 : x2);
  int get ey => deg == 1 ? y0 : (deg == 2 ? y1 : y2);

  /// The same curve drawn back to ([sx], [sy]).
  _Draw reversed(int sx, int sy) {
    if (deg == 1) return _Draw.line(sx, sy);
    if (deg == 2) return _Draw(2, x0, y0, sx, sy, 0, 0);
    return _Draw(3, x1, y1, x0, y0, sx, sy);
  }
}

class _Seg {
  _Seg(this.sx, this.sy, this.draw);
  final int sx, sy;
  final _Draw draw;
  int sub0 = 0, subLen = 0, bits = 0;
}

/// A command of a piece: op 0 move, 1 line, 2 quad, 3 cubic, 4 close.
class _Cmd {
  _Cmd(
    this.op, [
    this.x0 = 0,
    this.y0 = 0,
    this.x1 = 0,
    this.y1 = 0,
    this.x2 = 0,
    this.y2 = 0,
  ]);
  final int op;
  final int x0, y0, x1, y1, x2, y2;
}

class _Reg {
  _Reg(this.x, this.y, this.seg, this.v);
  final int x, y, seg, v;
}

class _Rev {
  _Rev(this.sx, this.sy, this.draw);
  final int sx, sy;
  final _Draw draw;
}

class _Rd {
  _Rd(this.b);
  final Uint8List b;
  int pos = 0;

  int get left => b.length - pos;

  int vi() {
    var v = 0;
    var mul = 1;
    for (var i = 0; i < 5; i++) {
      if (pos >= b.length) throw const QvlFormatException('truncated');
      final x = b[pos++];
      if (i == 4 && x > 0x0F) break;
      v += (x & 0x7F) * mul;
      if (x & 0x80 == 0) return v;
      mul *= 128;
    }
    throw const QvlFormatException('varint too long');
  }

  int zv() {
    final v = vi();
    return v.isEven ? v ~/ 2 : -((v + 1) ~/ 2);
  }

  int u8() {
    if (pos >= b.length) throw const QvlFormatException('truncated');
    return b[pos++];
  }
}

class _Decoder {
  _Decoder(this.bytes, this.page);
  final Uint8List bytes;
  final QvpPage page;
  late int quant;

  // piece state
  late List<_Rd> _s;
  int _opI = 0, _corrI = 0;
  List<_Seg> _segs = [];
  Map<int, List<int>> _starts = {};
  final List<_Reg> _reg = [];
  final Map<int, int> _regAt = {};
  final List<_Rev> _rev = [];
  int _budget = 0;

  QvlLayer run() {
    if (bytes.length < 72 ||
        bytes[0] != 0x51 ||
        bytes[1] != 0x56 ||
        bytes[2] != 0x4C ||
        bytes[3] != 0x31) {
      throw const QvlFormatException('not a letter layer');
    }
    final data = ByteData.sublistView(bytes);
    if (data.getUint16(4, Endian.little) != 1) {
      throw const QvlFormatException('unknown layer version');
    }
    quant = data.getUint16(6, Endian.little);
    final pageNo = data.getUint16(8, Endian.little);
    final nWords = data.getUint16(10, Endian.little);
    final nPaths = data.getUint32(12, Endian.little);
    if (quant == 0) throw const QvlFormatException('quant');
    if (pageNo != page.number ||
        nWords != page.words.length ||
        nPaths != page.paths.length) {
      throw const QvlFormatException('layer is for another page');
    }
    final sec = <Uint8List>[];
    var at = 72;
    for (var i = 0; i < 10; i++) {
      final len = data.getUint32(32 + i * 4, Endian.little);
      if (at + len > bytes.length) throw const QvlFormatException('section');
      sec.add(Uint8List.sublistView(bytes, at, at + len));
      at += len;
    }
    if (at != bytes.length) throw const QvlFormatException('trailing bytes');

    // ── tables ──
    final t = _Rd(sec[0]);
    final nLetters = t.vi(),
        nMembers = t.vi(),
        nWordMarks = t.vi(),
        nPieces = t.vi();
    if (nLetters * 2 + nMembers * 2 + nWordMarks * 3 + nPieces > t.left) {
      throw const QvlFormatException('tables');
    }
    final nAlpha = t.vi();
    if (nAlpha > t.left) throw const QvlFormatException('alphabet');
    final alphabet = <int>[];
    var code = 0;
    for (var i = 0; i < nAlpha; i++) {
      code += t.vi();
      alphabet.add(code);
    }
    final lWord = <int>[], lText = <int>[], lMembers = <int>[];
    var pw = 0;
    int? prevAt;
    for (var i = 0; i < nLetters; i++) {
      final h = t.u8();
      var word = pw;
      final hasWord = h & 128 != 0, next = h & 8 != 0;
      if (hasWord && next) throw const QvlFormatException('letter header');
      if (hasWord) {
        word += t.zv();
      } else if (next) {
        word = pw + 1;
      }
      if (word >= nWords || word < 0) {
        throw const QvlFormatException('letter word');
      }
      if (i == 0 || word != pw) prevAt = null;
      pw = word;
      final c = h & 7;
      final n = c == 7 ? t.vi() : c + 1;
      final ac = (h >> 5) & 3;
      int letterAt;
      if (ac == 3) {
        letterAt = t.vi();
      } else {
        letterAt = prevAt == null ? ac : prevAt + 1 + ac;
      }
      prevAt = letterAt;
      if (h & 16 != 0) {
        final nMore = t.vi();
        if (nMore == 0 || nMore > t.left) {
          throw const QvlFormatException('more_at');
        }
        for (var k = 0; k < nMore; k++) {
          t.vi();
        }
      }
      final ti = t.vi();
      if (ti >= alphabet.length) throw const QvlFormatException('letter text');
      lWord.add(word);
      lText.add(alphabet[ti]);
      lMembers.add(n);
    }
    var total = 0;
    for (final n in lMembers) {
      total += n;
    }
    if (total != nMembers) throw const QvlFormatException('member count');

    if (t.pos + nMembers > t.b.length) {
      throw const QvlFormatException('member flags');
    }
    final flags = Uint8List.sublistView(t.b, t.pos, t.pos + nMembers);
    t.pos += nMembers;
    final mPiece = <bool>[], mBody = <bool>[], mIdx = <int>[];
    var prevPage = 0, nextPiece = 0;
    for (final f in flags) {
      if (f >> 5 != 0) throw const QvlFormatException('member flags');
      final isPiece = f & 2 != 0;
      final d = t.zv();
      if (isPiece) {
        nextPiece = (nextPiece + d) % 4294967296;
        if (nextPiece >= nPieces) {
          throw const QvlFormatException('member piece');
        }
        mIdx.add(nextPiece);
        nextPiece += 1;
      } else {
        prevPage = (prevPage + d) % 4294967296;
        if (prevPage >= nPaths) throw const QvlFormatException('member path');
        mIdx.add(prevPage);
      }
      mPiece.add(isPiece);
      mBody.add(f & 1 != 0);
    }
    for (final f in flags) {
      if ((f >> 2) & 7 == 7) t.vi(); // a stored offset: not needed here
    }
    for (var i = 0; i < nWordMarks; i++) {
      t.zv();
      t.zv();
      t.vi();
    }
    final nGroups = t.vi();
    if (nGroups > nPieces || nGroups * 2 > t.left) {
      throw const QvlFormatException('piece groups');
    }
    final groups = <List<int>>[]; // [source, count]
    for (var i = 0; i < nGroups; i++) {
      final v = t.vi();
      final source = groups.isEmpty ? v : groups.last[0] + 1 + v;
      if (source >= nPaths) throw const QvlFormatException('piece source');
      groups.add([source, t.vi() + 1]);
    }
    final runs = <int>[];
    for (var i = 0; i < nPieces; i++) {
      runs.add(t.vi());
    }
    if (t.pos != t.b.length) throw const QvlFormatException('tables');

    // ── pieces ──
    _s = [for (var i = 1; i < 10; i++) _Rd(sec[i])];
    final pieces = <QvlPiece>[];
    var cx = 0, cy = 0;
    var runI = 0;
    for (final g in groups) {
      _loadGroup(g[0]);
      for (var k = 0; k < g[1]; k++) {
        final cmds = _decodePiece(runs[runI++]);
        cx = _cx;
        cy = _cy;
        pieces.add(QvlPiece(g[0], _toOutline(cmds)));
      }
      _cx = cx;
      _cy = cy;
    }
    if (pieces.length != nPieces) throw const QvlFormatException('piece count');

    // ── assemble ──
    final letters = <QvlLetter>[];
    final wordLetters = <int, List<int>>{};
    var m = 0;
    for (var i = 0; i < nLetters; i++) {
      final members = <QvlMember>[
        for (var k = 0; k < lMembers[i]; k++)
          QvlMember(mPiece[m + k], mIdx[m + k], mBody[m + k]),
      ];
      m += lMembers[i];
      wordLetters.putIfAbsent(lWord[i], () => []).add(letters.length);
      letters.add(QvlLetter(lWord[i], lText[i], members));
    }
    // A piece must lie on its source: a layer built from other page data
    // would put pieces elsewhere.
    for (final p in pieces) {
      final a = page.pathBounds(p.source), b = p.outline.bounds;
      if (a == null || b == null) continue;
      if (b.left < a.left - 0.5 ||
          b.right > a.right + 0.5 ||
          b.top < a.top - 0.5 ||
          b.bottom > a.bottom + 0.5) {
        throw const QvlFormatException('piece outside its source');
      }
    }
    return QvlLayer(letters, pieces, wordLetters);
  }

  // ── source segments ──

  int _cx = 0, _cy = 0; // the current point carried between pieces

  void _loadGroup(int source) {
    final p = page.paths[source];
    if (p.outline.ops.isEmpty) throw const QvlFormatException('empty source');
    final o = p.outline;
    final segs = <_Seg>[];
    int curX = 0, curY = 0, firstX = 0, firstY = 0, sub0 = 0;
    var open = false;
    var pi = 0;
    int px(int i) => (o.points[i] * quant).round();
    void finish() {
      if (curX != firstX || curY != firstY) {
        segs.add(_Seg(curX, curY, _Draw.line(firstX, firstY)));
      }
      final n = segs.length - sub0;
      for (var i = sub0; i < segs.length; i++) {
        segs[i].sub0 = sub0;
        segs[i].subLen = n;
      }
    }

    for (var k = 0; k < o.ops.length; k++) {
      final op = o.ops[k];
      if (op == QvpOp.move) {
        if (open) finish();
        curX = px(pi);
        curY = px(pi + 1);
        pi += 2;
        sub0 = segs.length;
        firstX = curX;
        firstY = curY;
        open = true;
      } else {
        final deg = op == QvpOp.line ? 1 : (op == QvpOp.quad ? 2 : 3);
        final v = [for (var j = 0; j < deg * 2; j++) px(pi + j)];
        pi += deg * 2;
        if (!open) {
          sub0 = segs.length;
          open = true;
        }
        final d = deg == 1
            ? _Draw(1, v[0], v[1], 0, 0, 0, 0)
            : deg == 2
                ? _Draw(2, v[0], v[1], v[2], v[3], 0, 0)
                : _Draw(3, v[0], v[1], v[2], v[3], v[4], v[5]);
        segs.add(_Seg(curX, curY, d));
        curX = d.ex;
        curY = d.ey;
      }
      if (o.closeAfter[k] == 1) {
        if (open) finish();
        open = false;
        curX = firstX;
        curY = firstY;
      }
    }
    if (open) finish();
    for (final s in segs) {
      if (s.sx.abs() >= _coordLimit || s.sy.abs() >= _coordLimit) {
        throw const QvlFormatException('source range');
      }
      s.bits = _vBits(s);
    }
    _segs = segs;
    _starts = {};
    for (var i = 0; i < segs.length; i++) {
      (_starts[_key(segs[i].sx, segs[i].sy)] ??= []).add(i);
    }
    _reg.clear();
    _regAt.clear();
    _rev.clear();
    _budget = segs.length;
  }

  static int _vBits(_Seg s) {
    var len = 0;
    var cx = s.sx, cy = s.sy;
    final d = s.draw;
    final pts = [d.x0, d.y0, d.x1, d.y1, d.x2, d.y2];
    for (var j = 0; j < d.deg; j++) {
      final dx = (pts[j * 2] - cx).abs(), dy = (pts[j * 2 + 1] - cy).abs();
      len += dx > dy ? dx : dy;
      cx = pts[j * 2];
      cy = pts[j * 2 + 1];
    }
    final n = len < 1 ? 1 : len;
    final bitLen = n.toRadixString(2).length;
    return (bitLen + 1).clamp(2, 16);
  }

  int _next(int k) {
    final s = _segs[k];
    return s.sub0 + (k - s.sub0 + 1) % s.subLen;
  }

  // ── readers ──

  static const int _sOps = 0,
      _sLens = 1,
      _sSeg = 2,
      _sBack = 3,
      _sTs = 4,
      _sCorr = 5,
      _sEsc = 6,
      _sXs = 7,
      _sYs = 8;

  int _op() {
    final b = _s[_sOps].b;
    final i = _opI ~/ 2;
    if (i >= b.length) throw const QvlFormatException('operations');
    final code = (b[i] >> (4 * (_opI % 2))) & 15;
    _opI++;
    return code;
  }

  int _corr() {
    final b = _s[_sCorr].b;
    final i = _corrI ~/ 4;
    if (i >= b.length) throw const QvlFormatException('corrections');
    final code = (b[i] >> (2 * (_corrI % 4))) & 3;
    _corrI++;
    if (code == 0) return 0;
    if (code == 1) return 1;
    if (code == 2) return -1;
    return _s[_sEsc].zv();
  }

  (int, int) _delta(int fx, int fy) {
    final x = fx + _s[_sXs].zv(), y = fy + _s[_sYs].zv();
    _check(x, y);
    return (x, y);
  }

  void _check(int x, int y) {
    if (x.abs() >= _coordLimit || y.abs() >= _coordLimit) {
      throw const QvlFormatException('coordinate range');
    }
  }

  int _seg() {
    final k = _s[_sSeg].vi();
    if (k >= _segs.length) throw const QvlFormatException('segment');
    return k;
  }

  int _segAt(List<int> list) {
    if (list.length == 1) return list[0];
    final i = _s[_sSeg].vi();
    if (i >= list.length) throw const QvlFormatException('segment position');
    return list[i];
  }

  int _v(_Seg s) {
    final v = _s[_sTs].vi();
    if (v > (1 << s.bits)) throw const QvlFormatException('split');
    return v;
  }

  (int, int) _corrected(int x, int y) {
    final cx = x + _corr();
    final cy = y + _corr();
    _check(cx, cy);
    return (cx, cy);
  }

  void _pushReg(int x, int y, int seg, int v) {
    if (_reg.length >= _maxRegistry) {
      throw const QvlFormatException('registry size');
    }
    _regAt[_key(x, y)] = _reg.length;
    _reg.add(_Reg(x, y, seg, v));
  }

  _Reg _regBack(int back) {
    if (back >= _reg.length) throw const QvlFormatException('registry');
    return _reg[_reg.length - 1 - back];
  }

  // ── splitting ──

  static int _uOf(int v, int bits) => v * (1 << (_uBits - bits));

  static int _lerp(int a, int b, int u) => a + _sar((b - a) * u, _uBits);

  static (int, int) _blossom(_Seg s, List<int> w) {
    final d = s.draw;
    final x = <int>[s.sx << 0, d.x0, d.x1, d.x2];
    final y = <int>[s.sy << 0, d.y0, d.y1, d.y2];
    final deg = d.deg;
    final xs = [for (var j = 0; j <= deg; j++) x[j] * (1 << _frac)];
    final ys = [for (var j = 0; j <= deg; j++) y[j] * (1 << _frac)];
    for (var level = 0; level < deg; level++) {
      for (var j = 0; j < deg - level; j++) {
        xs[j] = _lerp(xs[j], xs[j + 1], w[level]);
        ys[j] = _lerp(ys[j], ys[j + 1], w[level]);
      }
    }
    int round(int v) => _sar(v + (1 << (_frac - 1)), _frac);
    return (round(xs[0]), round(ys[0]));
  }

  static (int, int) _partPoint(_Seg s, int i, int u0, int u1) {
    final d = s.draw.deg;
    final w = [for (var k = 0; k < d; k++) k < d - i ? u0 : u1];
    return _blossom(s, w);
  }

  static (int, int) _pointAt(_Seg s, int u) =>
      _blossom(s, [for (var k = 0; k < s.draw.deg; k++) u]);

  // ── pieces ──

  List<_Cmd> _decodePiece(int nOps) {
    final cmds = <_Cmd>[];
    var first = (_cx, _cy);
    var open = false;
    var cx = _cx, cy = _cy;

    void close() {
      cmds.add(_Cmd(4));
      if (cx != first.$1 || cy != first.$2) {
        _rev.add(_Rev(cx, cy, _Draw.line(first.$1, first.$2)));
      }
      cx = first.$1;
      cy = first.$2;
    }

    void over() {
      if (cmds.length > _maxPieceCommands) {
        throw const QvlFormatException('piece commands');
      }
    }

    for (var n = 0; n < nOps; n++) {
      final code = _op();
      final sub = code == 0 ? _s[_sSeg].vi() : null;
      if (sub == 4) {
        close();
        open = false;
        over();
        continue;
      }
      if (sub == 1) {
        open = false;
        continue;
      }
      if (code == 7 || code == 8 || code == 9 || sub == 0) {
        if (open) close();
        late (int, int) p;
        if (code == 7) {
          final s = _segs[_seg()];
          p = (s.sx, s.sy);
        } else if (code == 8) {
          final r = _regBack(_s[_sBack].vi());
          p = (r.x, r.y);
        } else if (code == 9) {
          p = _onSegment();
        } else {
          p = _delta(cx, cy);
        }
        cmds.add(_Cmd(0, p.$1, p.$2));
        cx = p.$1;
        cy = p.$2;
        first = p;
        open = true;
        over();
        continue;
      }
      open = true;
      _Draw deltas(int deg) {
        var fx = cx, fy = cy;
        final v = <int>[];
        for (var k = 0; k < deg; k++) {
          final p = _delta(fx, fy);
          v
            ..add(p.$1)
            ..add(p.$2);
          fx = p.$1;
          fy = p.$2;
        }
        final d = deg == 1
            ? _Draw(1, v[0], v[1], 0, 0, 0, 0)
            : deg == 2
                ? _Draw(2, v[0], v[1], v[2], v[3], 0, 0)
                : _Draw(3, v[0], v[1], v[2], v[3], v[4], v[5]);
        _rev.add(_Rev(cx, cy, d));
        return d;
      }

      late _Draw d;
      if (code == 0 && sub == 2) {
        d = deltas(1);
      } else if (code == 0 && sub == 3) {
        d = deltas(2);
      } else if (code == 0) {
        throw const QvlFormatException('escape');
      } else if (code == 6) {
        d = deltas(3);
      } else if (code == 10 || code == 11 || code == 12) {
        late (int, int) e;
        if (code == 10) {
          final s = _segs[_seg()];
          e = (s.sx, s.sy);
        } else if (code == 11) {
          final r = _regBack(_s[_sBack].vi());
          e = (r.x, r.y);
        } else {
          e = _onSegment();
        }
        d = _Draw.line(e.$1, e.$2);
        _rev.add(_Rev(cx, cy, d));
      } else if (code == 1) {
        final list = _starts[_key(cx, cy)];
        if (list == null || list.isEmpty) {
          throw const QvlFormatException('run start');
        }
        var s = _segAt(list);
        final len = _s[_sLens].vi() + 1;
        if (len > _budget) throw const QvlFormatException('run length');
        if (cmds.length + len > _maxPieceCommands) {
          throw const QvlFormatException('piece commands');
        }
        _budget -= len;
        for (var j = 0; j < len; j++) {
          if (j > 0) s = _next(s);
          final sd = _segs[s].draw;
          cmds.add(_Cmd(sd.deg + 0, sd.x0, sd.y0, sd.x1, sd.y1, sd.x2, sd.y2));
          cx = sd.ex;
          cy = sd.ey;
        }
        continue;
      } else if (code == 5) {
        final back = _s[_sBack].vi();
        if (back >= _rev.length) throw const QvlFormatException('reverse');
        final r = _rev[_rev.length - 1 - back];
        d = r.draw.reversed(r.sx, r.sy);
      } else {
        d = _part(code, cx, cy);
      }
      cmds.add(_Cmd(d.deg, d.x0, d.y0, d.x1, d.y1, d.x2, d.y2));
      cx = d.ex;
      cy = d.ey;
      over();
    }
    if (open) close();
    over();
    if (cmds.isEmpty || cmds.first.op != 0) {
      throw const QvlFormatException('piece start');
    }
    _cx = cmds.first.x0;
    _cy = cmds.first.y0;
    return cmds;
  }

  (int, int) _onSegment() {
    final s = _seg();
    final seg = _segs[s];
    final v = _v(seg);
    final p = _corrected(
      _pointAt(seg, _uOf(v, seg.bits)).$1,
      _pointAt(seg, _uOf(v, seg.bits)).$2,
    );
    _pushReg(p.$1, p.$2, s, v);
    return p;
  }

  _Draw _part(int code, int cx, int cy) {
    int? startV;
    final list = _starts[_key(cx, cy)];
    int s, u0;
    if (code >= 13) {
      s = _seg();
      final v = _v(_segs[s]);
      startV = v;
      u0 = _uOf(v, _segs[s].bits);
    } else if (list != null && list.isNotEmpty) {
      s = _segAt(list);
      u0 = 0;
    } else if (_regAt[_key(cx, cy)] != null) {
      final r = _reg[_regAt[_key(cx, cy)]!];
      s = r.seg;
      u0 = _uOf(r.v, _segs[s].bits);
    } else {
      throw const QvlFormatException('part start');
    }
    final seg = _segs[s];
    int? endV;
    int u1;
    (int, int)? fixedEnd;
    final kind = code >= 13 ? code - 11 : code; // 2 end, 3 new, 4 registry
    if (kind == 2) {
      u1 = 1 << _uBits;
      fixedEnd = (seg.draw.ex, seg.draw.ey);
    } else if (kind == 3) {
      final v = _v(seg);
      endV = v;
      u1 = _uOf(v, seg.bits);
    } else {
      final r = _regBack(_s[_sBack].vi());
      if (r.seg != s) throw const QvlFormatException('part end');
      u1 = _uOf(r.v, seg.bits);
      fixedEnd = (r.x, r.y);
    }
    final deg = seg.draw.deg;
    final v = <int>[];
    for (var i = 1; i <= deg; i++) {
      if (fixedEnd != null && i == deg) {
        v
          ..add(fixedEnd.$1)
          ..add(fixedEnd.$2);
      } else {
        final pp = _partPoint(seg, i, u0, u1);
        final c = _corrected(pp.$1, pp.$2);
        v
          ..add(c.$1)
          ..add(c.$2);
      }
    }
    final d = deg == 1
        ? _Draw(1, v[0], v[1], 0, 0, 0, 0)
        : deg == 2
            ? _Draw(2, v[0], v[1], v[2], v[3], 0, 0)
            : _Draw(3, v[0], v[1], v[2], v[3], v[4], v[5]);
    if (startV != null) _pushReg(cx, cy, s, startV);
    if (endV != null) _pushReg(d.ex, d.ey, s, endV);
    return d;
  }

  QvpOutline _toOutline(List<_Cmd> cmds) {
    final ops = <int>[];
    final close = <int>[];
    final pts = <double>[];
    for (final c in cmds) {
      switch (c.op) {
        case 0:
          ops.add(QvpOp.move);
          close.add(0);
          pts
            ..add(c.x0 / quant)
            ..add(c.y0 / quant);
        case 1:
          ops.add(QvpOp.line);
          close.add(0);
          pts
            ..add(c.x0 / quant)
            ..add(c.y0 / quant);
        case 2:
          ops.add(QvpOp.quad);
          close.add(0);
          pts
            ..add(c.x0 / quant)
            ..add(c.y0 / quant)
            ..add(c.x1 / quant)
            ..add(c.y1 / quant);
        case 3:
          ops.add(QvpOp.cubic);
          close.add(0);
          pts
            ..add(c.x0 / quant)
            ..add(c.y0 / quant)
            ..add(c.x1 / quant)
            ..add(c.y1 / quant)
            ..add(c.x2 / quant)
            ..add(c.y2 / quant);
        default:
          if (close.isNotEmpty) close[close.length - 1] = 1;
      }
    }
    return QvpOutline(
      Uint8List.fromList(ops),
      Float64List.fromList(pts),
      Uint8List.fromList(close),
    );
  }
}
