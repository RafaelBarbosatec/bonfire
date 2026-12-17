import 'dart:ui';

import 'package:bonfire/base/bonfire_with_collision.dart';
import 'package:bonfire/bonfire.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The game constructor only stores the [BuildContext]; the tests never touch
/// Flutter-dependent APIs, so a fake is enough.
class _FakeBuildContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Counts how many times it is actually drawn.
class _Probe extends GameComponent {
  _Probe() {
    size = Vector2(40, 40);
  }

  int renders = 0;

  @override
  void render(Canvas canvas) {
    renders++;
    super.render(canvas);
  }
}

/// Behaves like a component added to the hud, which lives in the viewport.
class _HudProbe extends _Probe {
  @override
  bool get isHud => true;
}

/// Draws far above its own rect, like a tall sprite stack.
class _TallProbe extends _Probe {
  @override
  Rect get cullingRect => Rect.fromLTRB(
        position.x - 20,
        position.y - 400,
        position.x + 60,
        position.y + 40,
      );
}

/// A plain child: it does not cull itself, so it only stops rendering if the
/// culled parent skips its subtree.
class _Leaf extends PositionComponent {
  int renders = 0;

  @override
  void render(Canvas canvas) {
    renders++;
  }
}

class _TestGame extends BonfireWithCollision {
  _TestGame(List<GameComponent> components)
      : super(
          context: _FakeBuildContext(),
          map: WorldMap(const []),
          configDefault: BonfireCollisionConfigDefault(),
          components: components,
        );
}

Future<_TestGame> _boot(List<GameComponent> components) async {
  final game = _TestGame(components);
  game.onGameResize(Vector2(800, 600));
  // The camera needs a sized viewport before the world rect means anything.
  game.camera.viewport.size = Vector2(800, 600);
  game.camera.viewfinder.position = Vector2(400, 300);
  game.camera.viewfinder.zoom = 1;
  // ignore: invalid_use_of_internal_member
  await game.load();
  // ignore: invalid_use_of_internal_member
  game.mount();
  // Let the world and its children finish mounting, then tick a frame.
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
    game.update(1 / 60);
  }
  return game;
}

/// Renders just this component tree, as the camera would.
void _render(GameComponent component) {
  final recorder = PictureRecorder();
  component.renderTree(Canvas(recorder));
  recorder.endRecording().dispose();
}

/// Just outside the view, far enough that the camera rect cannot touch it.
Vector2 _past(Rect view, [double margin = 500]) =>
    Vector2(view.right + margin, view.bottom + margin);

/// Centre of the view, with the probe centred on it.
Vector2 _middle(Rect view) =>
    Vector2(view.center.dx, view.center.dy) - Vector2(20, 20);

void main() {
  test('a component outside the camera is not rendered', () async {
    final probe = _Probe();
    final game = await _boot([probe]);
    final view = game.camera.visibleWorldRect;
    expect(probe.isMounted, isTrue, reason: 'the probe must be in the world');
    expect(view.width, greaterThan(0), reason: 'the camera needs a view');

    probe.position = _past(view);
    game.update(0);

    expect(probe.isVisible, isFalse);
    _render(probe);
    expect(probe.renders, 0);
  });

  test('a component inside the camera is rendered', () async {
    final probe = _Probe();
    final game = await _boot([probe]);

    probe.position = _middle(game.camera.visibleWorldRect);
    game.update(0);

    expect(probe.isMounted, isTrue);
    expect(probe.isVisible, isTrue);
    _render(probe);
    expect(probe.renders, 1);
  });

  test('a culled component skips its whole subtree', () async {
    final probe = _Probe();
    final leaf = _Leaf();
    probe.add(leaf);
    final game = await _boot([probe]);

    probe.position = _past(game.camera.visibleWorldRect);
    game.update(0);

    _render(probe);
    expect(probe.renders, 0);
    expect(leaf.renders, 0);
  });

  test('visibility is refreshed every frame without needing a render',
      () async {
    // Regression: the old `isVisible` cache was only invalidated by `render`,
    // so once a component was culled it reported `false` forever.
    final probe = _Probe();
    final game = await _boot([probe]);
    final view = game.camera.visibleWorldRect;

    probe.position = _past(view);
    game.update(0);
    expect(probe.isVisible, isFalse);

    probe.position = _middle(view);
    game.update(0);
    expect(
      probe.isVisible,
      isTrue,
      reason: 'coming back into view must show up on the next frame, even '
          'though render never ran while it was culled',
    );
  });

  test('cullingRect decides for components that draw outside their rect',
      () async {
    final tall = _TallProbe();
    final game = await _boot([tall]);
    final view = game.camera.visibleWorldRect;

    // The footprint sits below the view; the body reaches up into it.
    tall.position = Vector2(view.center.dx, view.bottom + 20);
    game.update(0);

    expect(
      tall.toAbsoluteRect().overlaps(view),
      isFalse,
      reason: 'the plain component rect alone would have culled it',
    );
    expect(tall.isVisible, isTrue);
  });

  test('hud components are never culled', () async {
    final hud = _HudProbe();
    final game = await _boot([hud]);

    hud.position = _past(game.camera.visibleWorldRect);
    game.update(0);

    expect(hud.isHud, isTrue);
    expect(hud.isVisible, isTrue,
        reason: 'hud is drawn by the viewport, the world camera rect does '
            'not apply to it');
    _render(hud);
    expect(hud.renders, 1);
  });
}
