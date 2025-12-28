import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flame/text.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(
    const MaterialApp(
      title: 'FingerLock',
      debugShowCheckedModeBanner: false,
      home: GameWidget<FingerLockGame>.controlled(
        gameFactory: FingerLockGame.new,
      ),
    ),
  );
}

enum NodeState { idle, active, fail }

class SecurityNode extends CircleComponent
    with HasGameReference<FingerLockGame>, TapCallbacks, DragCallbacks {
  static const double nodeRadius = 40.0;
  static const double moveSpeed = 200.0; // píxeles por segundo
  static const double toleranceRadius = 0.0; // Sin margen de error - exactamente el tamaño del círculo

  NodeState _state = NodeState.idle;
  Vector2? _targetPosition;
  bool _isTouching = false;
  final Random _random = Random();
  
  // Guardar la posición local del toque (relativa al centro del círculo)
  Vector2? _localTouchPosition;
  // Flag para saber si el círculo ya comenzó a moverse
  bool _hasStartedMoving = false;

  SecurityNode({required Vector2 position})
      : super(
          radius: nodeRadius,
          position: position,
          paint: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.0
            ..color = Colors.cyanAccent,
        );

  NodeState get state => _state;

  @override
  void update(double dt) {
    super.update(dt);

    if (_state == NodeState.active) {
      // Mover hacia el objetivo si existe
      if (_targetPosition != null) {
        final direction = _targetPosition! - position;
        final distance = direction.length;

        if (distance > 5.0) {
          // Mover suavemente hacia el objetivo
          final moveDistance = moveSpeed * dt;
          if (distance <= moveDistance) {
            position.setFrom(_targetPosition!);
            _targetPosition = null;
            // Generar nuevo objetivo aleatorio
            _generateRandomTarget();
          } else {
            position += direction.normalized() * moveDistance;
          }
        } else {
          // Llegamos al objetivo, generar uno nuevo
          _generateRandomTarget();
        }
      } else {
        // Generar primer objetivo
        _generateRandomTarget();
      }

      // Verificar continuamente si el dedo sigue dentro del círculo
      // Solo verificamos si el círculo ya comenzó a moverse
      if (_isTouching && _localTouchPosition != null && _hasStartedMoving) {
        // La posición local es relativa al centro del círculo, así que solo verificamos la distancia
        final distanceToTouch = _localTouchPosition!.length;
        // Usar radio con tolerancia para dar más margen de error
        final effectiveRadius = nodeRadius + toleranceRadius;
        
        if (distanceToTouch > effectiveRadius) {
          // El dedo salió del círculo - GAME OVER
          _setState(NodeState.fail, triggerGameOver: true);
          _isTouching = false;
          _localTouchPosition = null;
          _hasStartedMoving = false;
        }
      }
      
      // Marcar que el círculo comenzó a moverse si tiene objetivo y se está moviendo
      if (_targetPosition != null) {
        final direction = _targetPosition! - position;
        final distance = direction.length;
        if (distance > 5.0) {
          _hasStartedMoving = true;
        }
      }
    }
  }

  void _generateRandomTarget() {
    final gameSize = game.size;
    _targetPosition = Vector2(
      _random.nextDouble() * (gameSize.x - nodeRadius * 2) + nodeRadius,
      _random.nextDouble() * (gameSize.y - nodeRadius * 2) + nodeRadius,
    );
  }

  void _setState(NodeState newState, {bool triggerGameOver = false}) {
    if (_state == newState) return;

    _state = newState;
    _updateColor();

    if (newState == NodeState.fail) {
      _targetPosition = null;
      // Solo notificar game over si se solicita explícitamente
      if (triggerGameOver) {
        game.onGameOver();
      }
    }
  }

  void _updateColor() {
    switch (_state) {
      case NodeState.idle:
        paint.color = Colors.cyanAccent;
        break;
      case NodeState.active:
        paint.color = Colors.greenAccent;
        break;
      case NodeState.fail:
        paint.color = Colors.redAccent;
        break;
    }
  }

  @override
  bool onTapDown(TapDownEvent event) {
    if (_state == NodeState.idle) {
      _isTouching = true;
      // Guardar la posición local del toque (relativa al centro del círculo)
      _localTouchPosition = event.localPosition;
      _setState(NodeState.active);
      return true;
    }
    return false;
  }

  @override
  bool onDragStart(DragStartEvent event) {
    super.onDragStart(event);
    if (_state == NodeState.active) {
      _isTouching = true;
      // Guardar la posición local del toque (relativa al centro del círculo)
      _localTouchPosition = event.localPosition;
      return true;
    }
    return false;
  }

  @override
  bool onDragUpdate(DragUpdateEvent event) {
    super.onDragUpdate(event);
    if (_state == NodeState.active) {
      // Actualizar la posición local del toque
      try {
        // Intentar obtener localPosition directamente
        final localPos = (event as dynamic).localPosition as Vector2?;
        if (localPos != null) {
          _localTouchPosition = localPos;
        } else {
          // Si no hay localPosition, intentar usar delta
          final delta = (event as dynamic).delta as Vector2?;
          if (delta != null && _localTouchPosition != null) {
            _localTouchPosition = _localTouchPosition! + delta;
          }
        }
      } catch (e) {
        // Si falla, mantener la última posición conocida
      }
      
      // La verificación continua se hace en update(), pero también verificamos aquí
      // para respuesta inmediata
      if (_localTouchPosition != null) {
        final distanceToTouch = _localTouchPosition!.length;
        // Usar radio con tolerancia para dar más margen de error
        final effectiveRadius = nodeRadius + toleranceRadius;
        if (distanceToTouch > effectiveRadius) {
          // El dedo salió del círculo - GAME OVER
          _setState(NodeState.fail, triggerGameOver: true);
          _isTouching = false;
          _localTouchPosition = null;
        }
      }
      return true;
    }
    return false;
  }

  @override
  bool onDragEnd(DragEndEvent event) {
    super.onDragEnd(event);
    if (_state == NodeState.active) {
      _isTouching = false;
      _localTouchPosition = null;
      // Se soltó el dedo mientras estaba activo - GAME OVER
      _setState(NodeState.fail, triggerGameOver: true);
      return true;
    }
    return false;
  }

  @override
  bool onTapUp(TapUpEvent event) {
    if (_state == NodeState.active) {
      _isTouching = false;
      _localTouchPosition = null;
      // Se soltó el dedo mientras estaba activo - GAME OVER
      _setState(NodeState.fail, triggerGameOver: true);
      return true;
    }
    return false;
  }

  void reset() {
    _setState(NodeState.idle);
    _targetPosition = null;
    _localTouchPosition = null;
    _isTouching = false;
    _hasStartedMoving = false;
  }
}

class GameOverText extends TextComponent with HasGameReference<FingerLockGame> {
  bool _isVisible = false;

  GameOverText()
      : super(
          text: 'GAME OVER',
          textRenderer: TextPaint(
            style: const TextStyle(
              fontSize: 48,
              fontWeight: FontWeight.bold,
              color: Colors.redAccent,
              letterSpacing: 2.0,
            ),
          ),
        );

  @override
  Future<void> onLoad() async {
    super.onLoad();
    anchor = Anchor.center;
    position = game.size / 2;
  }

  @override
  void render(Canvas canvas) {
    if (_isVisible) {
      super.render(canvas);
    }
  }

  void show() {
    _isVisible = true;
  }

  void hide() {
    _isVisible = false;
  }
}

class RestartButton extends RectangleComponent
    with HasGameReference<FingerLockGame>, TapCallbacks {
  RestartButton()
      : super(
          size: Vector2(120, 40),
          paint: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = Colors.cyanAccent,
        );

  late TextComponent _text;

  @override
  Future<void> onLoad() async {
    super.onLoad();
    anchor = Anchor.topLeft;
    position = Vector2(20, 20);

    _text = TextComponent(
      text: 'RESTART',
      textRenderer: TextPaint(
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Colors.cyanAccent,
        ),
      ),
      anchor: Anchor.center,
      position: size / 2,
    );
    add(_text);
  }

  @override
  bool onTapDown(TapDownEvent event) {
    game.resetGame();
    return true;
  }
}

class FingerLockGame extends FlameGame with HasGameReference {
  SecurityNode? _securityNode;
  GameOverText? _gameOverText;
  RestartButton? _restartButton;

  @override
  Color backgroundColor() => Colors.black;

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    
    // Crear el nodo de seguridad en el centro de la pantalla
    _securityNode = SecurityNode(
      position: size / 2,
    );
    
    add(_securityNode!);
    
    // Crear el texto de Game Over
    _gameOverText = GameOverText();
    add(_gameOverText!);
    
    // Crear el botón de reinicio en la esquina superior izquierda
    _restartButton = RestartButton();
    add(_restartButton!);
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    // Re-centrar el nodo si está inicializado
    if (_securityNode != null) {
      _securityNode!.position = size / 2;
    }
    // Re-centrar el texto de Game Over
    if (_gameOverText != null) {
      _gameOverText!.position = size / 2;
    }
    // El botón de reinicio se mantiene en la esquina
  }

  void onGameOver() {
    _gameOverText?.show();
  }

  void resetGame() {
    _securityNode?.reset();
    _gameOverText?.hide();
  }
}

