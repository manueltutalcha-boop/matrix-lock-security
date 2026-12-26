import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/lock_config.dart';
import '../services/platform_bridge.dart';
import 'pattern_lock_grid.dart';

/// 2-Step Password/Pattern Recovery Dialog:
/// Step 1: Secret question & answer (offline SHA-256 verified)
/// Step 2: Fingerprint-only fallback (`BIOMETRIC_STRONG`) if user forgot everything
/// Step 3: Optional immediate reset of Pattern 3x3 or PIN before unlocking.
Future<bool> showRecoveryDialog(
  BuildContext context, {
  required LockConfig config,
  required bool resetConfigGuard,
  required Color accentColor,
  bool preferPatternReset = true,
}) async {
  final answerController = TextEditingController();
  final pinController = TextEditingController();
  final pinConfirmController = TextEditingController();

  var verified = false;
  var showBiometricFallback = !config.hasRecoveryQuestion;
  var resetMode = preferPatternReset ? 'pattern' : 'pin';
  var patternStatus = 'Dibuja un patrón nuevo (mínimo 4 puntos)';
  List<int>? firstPattern;
  String? errorMessage;
  var busy = false;

  final recovered = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          Future<void> verifyAnswer() async {
            if (busy) return;
            final raw = answerController.text.trim();
            if (raw.isEmpty) {
              setModalState(() => errorMessage = 'Escribe tu respuesta.');
              return;
            }
            setModalState(() {
              busy = true;
              errorMessage = null;
            });
            final ok = await PlatformBridge.verifyRecoveryAnswer(raw);
            if (!ctx.mounted) return;
            if (ok) {
              HapticFeedback.mediumImpact();
              setModalState(() {
                busy = false;
                verified = true;
                errorMessage = null;
              });
            } else {
              HapticFeedback.heavyImpact();
              setModalState(() {
                busy = false;
                showBiometricFallback = true;
                errorMessage =
                    'Respuesta incorrecta. Intenta de nuevo o usa tu huella dactilar.';
              });
            }
          }

          Future<void> triggerFingerprint() async {
            if (busy) return;
            setModalState(() {
              busy = true;
              errorMessage = null;
            });
            final auth = await PlatformBridge.authenticateBiometric();
            if (!ctx.mounted) return;
            if (auth.success) {
              HapticFeedback.mediumImpact();
              setModalState(() {
                busy = false;
                verified = true;
                errorMessage = null;
              });
            } else {
              setModalState(() {
                busy = false;
                errorMessage =
                    auth.error ?? 'No se pudo validar la huella dactilar.';
              });
            }
          }

          Future<void> saveNewPinAndFinish() async {
            final a = pinController.text;
            final b = pinConfirmController.text;
            if (a.length < 4 || a.length > 8) {
              setModalState(
                () => errorMessage = 'El PIN debe tener entre 4 y 8 dígitos.',
              );
              return;
            }
            if (a != b) {
              setModalState(() => errorMessage = 'Los PIN no coinciden.');
              return;
            }
            await PlatformBridge.resetCredentials(
              newPin: a,
              resetConfigGuard: resetConfigGuard,
            );
            if (ctx.mounted) Navigator.of(ctx).pop(true);
          }

          if (!verified) {
            final canUseFingerprint =
                config.biometricRecoveryEnabled && config.biometricAvailable;

            return AlertDialog(
              backgroundColor: const Color(0xFF101410),
              title: const Text('Recuperar acceso'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (config.hasRecoveryQuestion) ...[
                      const Text(
                        'Paso 1: Responde tu pregunta secreta',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        config.recoveryQuestion,
                        style: TextStyle(
                          color: accentColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: answerController,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => verifyAnswer(),
                        decoration: const InputDecoration(
                          labelText: 'Tu respuesta',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: accentColor,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: busy ? null : verifyAnswer,
                          child: const Text('Verificar respuesta'),
                        ),
                      ),
                      if (canUseFingerprint && !showBiometricFallback) ...[
                        const SizedBox(height: 8),
                        Center(
                          child: TextButton(
                            onPressed: () => setModalState(
                              () => showBiometricFallback = true,
                            ),
                            child: const Text(
                              '¿Olvidaste también la respuesta?',
                            ),
                          ),
                        ),
                      ],
                    ] else if (!canUseFingerprint) ...[
                      const Text(
                        'Aún no has configurado una pregunta secreta ni huella dactilar de respaldo en Matrix Config.',
                        style: TextStyle(color: Colors.white70, fontSize: 13.5),
                      ),
                    ],
                    if (showBiometricFallback && canUseFingerprint) ...[
                      if (config.hasRecoveryQuestion)
                        const Divider(height: 24, color: Colors.white12),
                      const Text(
                        'Último respaldo: Huella dactilar',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: busy ? null : triggerFingerprint,
                          icon: Icon(Icons.fingerprint, color: accentColor),
                          label: const Text('Desbloquear con huella dactilar'),
                        ),
                      ),
                    ],
                    if (errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorMessage!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancelar'),
                ),
              ],
            );
          }

          // Verified -> allow resetting Pattern or PIN immediately, or unlock now
          return AlertDialog(
            backgroundColor: const Color(0xFF101410),
            title: const Text('Identidad verificada'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Crea una nueva clave ahora o desbloquea directamente.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'pattern', label: Text('Patrón')),
                      ButtonSegment(value: 'pin', label: Text('PIN')),
                    ],
                    selected: {resetMode},
                    onSelectionChanged: (sel) => setModalState(() {
                      resetMode = sel.first;
                      errorMessage = null;
                      firstPattern = null;
                      patternStatus = 'Dibuja un patrón nuevo (mínimo 4 puntos)';
                    }),
                  ),
                  const SizedBox(height: 12),
                  if (resetMode == 'pattern') ...[
                    Text(
                      patternStatus,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    PatternLockGrid(
                      dimension: 220,
                      accentColor: accentColor,
                      onPatternComplete: (pattern) async {
                        if (pattern.length < 4) {
                          setModalState(
                            () => patternStatus = 'Conecta al menos 4 puntos',
                          );
                          return;
                        }
                        if (firstPattern == null) {
                          setModalState(() {
                            firstPattern = pattern;
                            patternStatus = 'Confirma el mismo patrón';
                          });
                          return;
                        }
                        var match = firstPattern!.length == pattern.length;
                        for (var i = 0; match && i < pattern.length; i++) {
                          if (firstPattern![i] != pattern[i]) match = false;
                        }
                        if (!match) {
                          setModalState(() {
                            firstPattern = null;
                            patternStatus = 'No coinciden. Dibuja otra vez.';
                          });
                          return;
                        }
                        await PlatformBridge.resetCredentials(
                          newPattern: pattern,
                          resetConfigGuard: resetConfigGuard,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      },
                    ),
                  ] else ...[
                    TextField(
                      controller: pinController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 8,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Nuevo PIN (4-8 dígitos)',
                      ),
                    ),
                    TextField(
                      controller: pinConfirmController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 8,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Confirmar PIN',
                      ),
                    ),
                    if (errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          errorMessage!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: saveNewPinAndFinish,
                        child: const Text('Guardar PIN y desbloquear'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Solo desbloquear'),
              ),
            ],
          );
        },
      );
    },
  );

  answerController.dispose();
  pinController.dispose();
  pinConfirmController.dispose();

  return recovered == true;
}
