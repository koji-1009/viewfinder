import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Returns a [Matrix4] that scales by [scale] centered on [focal]
/// (in local coordinates of the viewport).
Matrix4 scaleAroundFocal({required Offset focal, required double scale}) {
  return Matrix4.identity()
    ..translateByDouble(focal.dx, focal.dy, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1)
    ..translateByDouble(-focal.dx, -focal.dy, 0, 1);
}

/// Rotation angle of [m]'s 2D linear part, in radians.
double rotationOf(Matrix4 m) => math.atan2(m.storage[1], m.storage[0]);

/// Returns [base] rotated by [radians] around [focal] (in local
/// coordinates of the viewport).
Matrix4 rotateAroundFocal({
  required Matrix4 base,
  required Offset focal,
  required double radians,
}) {
  return Matrix4.identity()
    ..translateByDouble(focal.dx, focal.dy, 0, 1)
    ..rotateZ(radians)
    ..translateByDouble(-focal.dx, -focal.dy, 0, 1)
    ..multiply(base);
}

/// Splits a scroll delta into the components along and across [axis].
({double along, double cross}) splitScrollDelta(Offset delta, Axis axis) =>
    axis == Axis.horizontal
    ? (along: delta.dx, cross: delta.dy)
    : (along: delta.dy, cross: delta.dx);

/// Where an image of [imageSize] is painted with [fit] inside a box of
/// [box] — centred, as [Image] paints with its default alignment. For
/// `cover` that is the whole box: the image overflows and is clipped.
Rect paintedContentRect(BoxFit fit, Size imageSize, Size box) => Alignment
    .center
    .inscribe(applyBoxFit(fit, imageSize, box).destination, Offset.zero & box);

/// Axis-aligned bounding box on screen for [content] transformed by
/// [m]. [content] is a rect in the untransformed viewport's coordinates:
/// the whole viewport, or where a photo is painted inside it. Correct
/// under rotation, since the bbox is computed from all four projected
/// corners.
({double minX, double maxX, double minY, double maxY}) contentBbox(
  Matrix4 m,
  Rect content,
) {
  // Unrolled into locals: this runs per frame during gestures and
  // animations (translation clamp + swipe-gate derivation), so no
  // per-call allocation.
  final v = m.storage;
  final l = content.left;
  final t = content.top;
  final r = content.right;
  final b = content.bottom;
  final x0 = v[0] * l + v[4] * t + v[12]; // (l, t)
  final y0 = v[1] * l + v[5] * t + v[13];
  final x1 = v[0] * r + v[4] * t + v[12]; // (r, t)
  final y1 = v[1] * r + v[5] * t + v[13];
  final x2 = v[0] * l + v[4] * b + v[12]; // (l, b)
  final y2 = v[1] * l + v[5] * b + v[13];
  final x3 = v[0] * r + v[4] * b + v[12]; // (r, b)
  final y3 = v[1] * r + v[5] * b + v[13];
  return (
    minX: math.min(math.min(x0, x1), math.min(x2, x3)),
    maxX: math.max(math.max(x0, x1), math.max(x2, x3)),
    minY: math.min(math.min(y0, y1), math.min(y2, y3)),
    maxY: math.max(math.max(y0, y1), math.max(y2, y3)),
  );
}

/// Standard iOS rubber-band coefficient: at the edge, the user moves
/// the content by ~`c × delta` for small `delta`, with diminishing
/// returns as `delta → ∞`.
const double _kRubberBandCoefficient = 0.55;

/// Maps a raw over-pan distance to the elastic displacement actually
/// shown on screen. The asymptote is the viewport dimension, so the
/// content can never be pulled fully off-screen.
double _rubberBand(double rawOverPan, double viewportDim) {
  if (rawOverPan <= 0 || viewportDim <= 0) return 0;
  return (1 - 1 / (rawOverPan * _kRubberBandCoefficient / viewportDim + 1)) *
      viewportDim;
}

/// Translation delta that keeps one axis of the content's bbox
/// (`min..max`) inside a viewport of [viewportDim]: content smaller
/// than the viewport is centered; otherwise an off-edge bound is
/// nudged back — elastically when [elastic].
double _clampAxisDelta({
  required double min,
  required double max,
  required double viewportDim,
  required bool elastic,
}) {
  final extent = max - min;
  if (extent <= viewportDim) {
    // Content smaller than viewport on this axis → center it.
    final toCenter = (viewportDim - extent) / 2 - min;
    if (!elastic) return toCenter;
    // Elastic: rubber-band around the centered position. Hard-centering
    // here while the overflow branch below gives elastically would make
    // the displayed position discontinuous at extent == viewportDim — a
    // two-finger drag at the initial scale jitters d.scale across 1.0,
    // so the content would flicker between centered and dragged on
    // alternating frames.
    return toCenter - toCenter.sign * _rubberBand(toCenter.abs(), viewportDim);
  }
  // Allow the bbox to span the full viewport; nudge back when off-edge.
  if (min > 0) {
    // Content's low edge pulled past the viewport's low edge.
    return elastic ? -min + _rubberBand(min, viewportDim) : -min;
  }
  if (max < viewportDim) {
    // Content's high edge pulled past the viewport's high edge.
    final overshoot = viewportDim - max;
    return elastic
        ? overshoot - _rubberBand(overshoot, viewportDim)
        : overshoot;
  }
  return 0;
}

/// [m] translated so [content] (a rect in the untransformed viewport's
/// coordinates) stays inside [viewport]: centered on an axis where it
/// fits, edge to edge where it overflows — with elastic give past the
/// bounds when [elastic]. Returns [m] itself when it needs no change, or
/// while [viewport] is empty.
Matrix4 clampToViewport(
  Matrix4 m,
  Size viewport,
  Rect content, {
  bool elastic = false,
}) {
  if (viewport.isEmpty) return m;
  final bbox = contentBbox(m, content);
  final dx = _clampAxisDelta(
    min: bbox.minX,
    max: bbox.maxX,
    viewportDim: viewport.width,
    elastic: elastic,
  );
  final dy = _clampAxisDelta(
    min: bbox.minY,
    max: bbox.maxY,
    viewportDim: viewport.height,
    elastic: elastic,
  );
  if (dx == 0 && dy == 0) return m;
  return m.clone()
    ..storage[12] += dx
    ..storage[13] += dy;
}

/// The raw over-pan that [_rubberBand] shows as [shown]: its inverse.
double _rubberBandPull(double shown, double viewportDim) {
  if (shown <= 0 || viewportDim <= 0) return 0;
  // No pull shows a whole viewport dimension; what lies further out than
  // the band stretches (a free placement) reads as most of one.
  final slack = math.max(viewportDim - shown, viewportDim / 10);
  return shown * viewportDim / (_kRubberBandCoefficient * slack);
}

/// The inverse of [clampToViewport] with `elastic`: [m] with what it
/// shows past the bounds stretched back into the pull that shows it, for
/// a hand that takes hold of the content while it is out there — clamped
/// elastically again, it stays where it is. Returns [m] itself when it
/// is within the bounds.
Matrix4 unclampFromViewport(Matrix4 m, Size viewport, Rect content) {
  final rest = clampToViewport(m, viewport, content);
  if (identical(rest, m)) return m;
  double pull(double give, double viewportDim) =>
      give.sign * _rubberBandPull(give.abs(), viewportDim);
  final give = Offset(
    m.storage[12] - rest.storage[12],
    m.storage[13] - rest.storage[13],
  );
  return rest
    ..storage[12] += pull(give.dx, viewport.width)
    ..storage[13] += pull(give.dy, viewport.height);
}

/// 2D scale factor of [m], derived from the X column length.
///
/// Use this instead of [Matrix4.getMaxScaleOnAxis] for the photo
/// viewer's clamps and external scale reporting. The view's matrices
/// are built with `scaleByDouble(s, s, 1, 1)` (Z = 1 always), so when
/// the user pinches the X/Y scale below 1, [Matrix4.getMaxScaleOnAxis]
/// returns 1 (Z dominates), masking the shrink and breaking the
/// `minScale` clamp.
///
/// Rotation is folded into X/Y but preserves the column length, so
/// taking the X column's magnitude gives the uniform 2D scale
/// regardless of rotation.
double xyScale(Matrix4 m) {
  final s = m.storage;
  return math.sqrt(s[0] * s[0] + s[1] * s[1] + s[2] * s[2]);
}
