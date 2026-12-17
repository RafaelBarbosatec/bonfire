import 'dart:async';

import 'package:bonfire/bonfire.dart';
import 'package:bonfire/input/pointer_detector.dart';
import 'package:flutter/widgets.dart';

/// Base of the all components in the Bonfire
abstract class GameComponent extends PositionComponent
    with
        BonfireHasGameRef,
        PointerDetectorHandler,
        HasPaint,
        CollisionCallbacks,
        WithUtil,
        WithAttack {
  Map<String, dynamic>? properties;

  /// When true this component render above all components in game.
  bool renderAboveComponents = false;
  bool get isHud => _isHud;
  bool _isHud = false;
  bool _visible = false;
  int _visibleFrame = -1;

  /// Everything this component draws, in world coordinates.
  ///
  /// Defaults to [toAbsoluteRect]. Override it when the drawing is larger than
  /// the component — a tall sprite stack, an aura, a drop shadow — otherwise
  /// the frame would cull the component while part of it is still on screen.
  Rect get cullingRect => toAbsoluteRect();

  /// Whether the component is inside the camera on this frame.
  ///
  /// Evaluated at most once per frame and stamped with
  /// [BonfireGameInterface.frameCounter], so it never goes stale and does not
  /// depend on `render` having run: a component that was culled reports `true`
  /// again as soon as it comes back into view. HUD components are always
  /// visible.
  bool get isVisible {
    if (isHud) {
      // HUD lives in the viewport, not in the world: the world camera rect
      // says nothing about it.
      return true;
    }
    if (!hasGameRef) {
      return false;
    }
    final game = gameRef;
    final frame = game.frameCounter;
    if (_visibleFrame == frame) {
      return _visible;
    }
    _visibleFrame = frame;
    // Before the first layout there is no camera rect to test against.
    return _visible = !game.hasLayout || isVisibleInCamera();
  }

  bool get isHidded => paint.color == const Color(0x00000000);

  void hideComp() {
    paint.color = const Color(0x00000000);
  }

  void showComp() {
    paint.color = const Color(0xFFFFFFFF);
  }

  /// Get BuildContext
  BuildContext get context => gameRef.context;

  double lastAngle = 0;

  bool _gameMounted = false;
  bool get gameMonuted => _gameMounted;

  @override
  set angle(double a) {
    lastAngle = super.angle;
    super.angle = a;
  }

  Rect? _rectCollision;

  double lastDt = 0;

  @override
  int get priority {
    if (renderAboveComponents && hasGameRef) {
      return LayerPriority.getAbovePriority(gameRef.highestPriority);
    }
    final priorityOffset = hasGameRef ? gameRef.map.renderPriorityOffsetY : 0.0;
    return LayerPriority.getComponentPriority(
      (rectCollision.bottom + priorityOffset).floor(),
    );
  }

  @override
  void update(double dt) {
    lastDt = dt;
    super.update(dt);
  }

  @override
  void renderTree(Canvas canvas) {
    // Flame walks every child on every frame, in the camera or not. Culling
    // here skips the component and its subtree before any canvas op is
    // recorded: no save/translate, no draw call, no clip work downstream.
    if (!isVisible) {
      return;
    }
    super.renderTree(canvas);
  }

  /// Return screen position of this component.
  Vector2 screenPosition() {
    if (hasGameRef) {
      return gameRef.worldToScreen(
        position,
      );
    }
    return Vector2.zero();
  }

  /// Method that checks if this component is visible on the screen
  @mustCallSuper
  bool isVisibleInCamera() {
    if (hasGameRef) {
      return gameRef.isVisibleInCamera(this);
    }
    return false;
  }

  @override
  Future<void> addAll(Iterable<Component> components) {
    components.forEach(_confHitBoxRender);
    return super.addAll(components);
  }

  @override
  FutureOr<void> add(Component component) async {
    _confHitBoxRender(component);
    if (component is ShapeHitbox) {
      _rectCollision = null;
    }
    return super.add(component);
  }

  void _confHitBoxRender(Component component) {
    if (component is ShapeHitbox && gameRef.showCollisionArea) {
      final paintCollition = Paint()
        ..color = gameRef.collisionAreaColor ?? const Color(0xffffffff);
      if (this is WithSensor) {
        paintCollition.color = WithSensor.color;
      }
      component.paint = paintCollition;
      component.renderShape = true;
    }
  }

  bool get containsShapeHitbox {
    return shapeHitboxes.isNotEmpty;
  }

  Iterable<ShapeHitbox> get shapeHitboxes => children.query<ShapeHitbox>();

  Rect get rectCollision {
    if (_rectCollision == null) {
      final list = children.query<ShapeHitbox>();
      if (list.isNotEmpty) {
        _rectCollision = list.fold(
          list.first.toRect(),
          (previousValue, element) {
            return previousValue!.expandToInclude(element.toRect());
          },
        );
      }
    }

    final absoluteRect = toAbsoluteRect();

    if (_rectCollision != null) {
      return _rectCollision!.translate(
        absoluteRect.left,
        absoluteRect.top,
      );
    } else {
      return absoluteRect;
    }
  }

  RaycastResult<ShapeHitbox>? raycast(
    Vector2 direction, {
    Vector2? origin,
    double? maxDistance,
    Iterable<ShapeHitbox>? ignoreHitboxes,
  }) {
    try {
      return gameRef.raycast(
        Ray2(
          origin: origin ?? rectCollision.center.toVector2(),
          direction: direction,
        ),
        maxDistance: maxDistance,
        ignoreHitboxes: [
          ...children.query<ShapeHitbox>(),
          ..._getSensorsHitbox(),
          ...ignoreHitboxes ?? [],
        ],
      );
    } catch (e) {
      return null;
    }
  }

  List<RaycastResult<ShapeHitbox>> raycastAll(
    int numberOfRays, {
    Vector2? origin,
    double? maxDistance,
    double startAngle = 0,
    double sweepAngle = tau,
    List<Ray2>? rays,
    List<ShapeHitbox>? ignoreHitboxes,
  }) {
    try {
      return gameRef.raycastAll(
        origin ?? rectCollision.center.toVector2(),
        numberOfRays: numberOfRays,
        maxDistance: maxDistance,
        startAngle: startAngle,
        sweepAngle: sweepAngle,
        rays: rays,
        ignoreHitboxes: [
          ...children.query<ShapeHitbox>(),
          ..._getSensorsHitbox(),
          ...ignoreHitboxes ?? [],
        ],
      );
    } catch (e) {
      return [];
    }
  }

  Iterable<RaycastResult<ShapeHitbox>> raytrace(
    Ray2 ray, {
    int maxDepth = 10,
    List<ShapeHitbox>? ignoreHitboxes,
  }) {
    try {
      return gameRef.raytrace(
        ray,
        maxDepth: maxDepth,
        ignoreHitboxes: [
          ...children.query<ShapeHitbox>(),
          ..._getSensorsHitbox(),
          ...ignoreHitboxes ?? [],
        ],
      );
    } catch (e) {
      return [];
    }
  }

  List<ShapeHitbox> _getSensorsHitbox() {
    final sensorHitBox = <ShapeHitbox>[];
    gameRef.query<WithSensor>(onlyVisible: true).forEach((e) {
      sensorHitBox.addAll(e.children.query<ShapeHitbox>());
    });
    return sensorHitBox;
  }

  @override
  void onMount() {
    super.onMount();
    paint.isAntiAlias = false;
    _isHud = componentIsHud;
  }

  @override
  Future<void> onLoad() async => super.onLoad();

  void onGameDetach() {
    _gameMounted = false;
  }

  void onGameMounted() {
    _gameMounted = true;
    children.query<GameComponent>().forEach((c) {
      c.onGameMounted();
    });
  }
}
