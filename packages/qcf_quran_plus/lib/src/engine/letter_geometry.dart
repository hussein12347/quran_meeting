import 'dart:ui' as ui;

import 'qvl_layer.dart';
import 'qvp_paint.dart';

/// Which ink of a letter a highlight colours (the engine's letter parts).
enum LetterPart {
  /// The letter's body and its marks (harakat, shadda and so on).
  all,

  /// Only the body ink of the letter.
  body,

  /// Only the marks of the letter.
  marks,
}

final Expando<ui.Path> _piecePaths = Expando();

/// The drawable path of a cut piece of a letter layer.
ui.Path pieceDrawPath(QvlPiece piece) =>
    _piecePaths[piece] ??= buildOutlinePath(piece.outline);

/// The member's path in page units (a whole page path or a cut piece).
ui.Path memberPath(InkPage ink, QvlLayer layer, QvlMember m) => m.isPiece
    ? pieceDrawPath(layer.pieces[m.index])
    : ink.paths.pathAt(m.index);

/// The box of a letter in page units, from its body ink (or all of its ink
/// when it has no body). Null when it has no ink.
ui.Rect? letterBox(InkPage ink, QvlLayer layer, QvlLetter letter,
    {bool bodyOnly = true}) {
  ui.Rect? box;
  for (final pass in bodyOnly ? const [true, false] : const [false]) {
    for (final m in letter.members) {
      if (bodyOnly && m.isBody != pass) continue;
      final r = memberPath(ink, layer, m).getBounds();
      if (r.isEmpty && r.width == 0 && r.height == 0) continue;
      box = box == null ? r : box.expandToInclude(r);
    }
    if (box != null) break;
  }
  return box;
}

/// The index (spelling order, 0-based) of the letter of page word
/// [wordIndex] under [x] (page units, relative to the word's own ink), or -1.
int letterAt(InkPage ink, QvlLayer layer, int wordIndex, double x) {
  final list = layer.wordLetters[wordIndex];
  if (list == null) return -1;
  var best = -1;
  var bestD = double.infinity;
  for (var k = 0; k < list.length; k++) {
    final box = letterBox(ink, layer, layer.letters[list[k]]);
    if (box == null) continue;
    final d =
        x < box.left ? box.left - x : (x > box.right ? x - box.right : 0.0);
    final c = (x - (box.left + box.right) / 2).abs();
    final score = d * 1000 + c;
    if (score < bestD) {
      bestD = score;
      best = k;
    }
  }
  return best;
}
