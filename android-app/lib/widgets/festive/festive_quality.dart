import 'package:flutter/foundation.dart';

export '../../services/festive_service.dart' show FestiveIntensity;

/// Optional deterministic rendering overrides for golden tests and widget tests.
@immutable
class FestiveRenderOptions {
  final int seed;
  final bool animate;
  final bool enableShader;
  final Duration? fixedElapsed;

  const FestiveRenderOptions({
    this.seed = 20261219,
    this.animate = true,
    this.enableShader = true,
    this.fixedElapsed,
  });

  static const FestiveRenderOptions standard = FestiveRenderOptions();
}
