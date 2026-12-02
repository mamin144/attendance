import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/utils/app_exceptions.dart';

/// Camera screen for capturing face photos during check-in/out
class CameraScreen extends StatefulWidget {
  final bool isCheckingIn;
  final Function(XFile photo) onPhotoCapture;
  final VoidCallback onCancel;

  const CameraScreen({
    super.key,
    required this.isCheckingIn,
    required this.onPhotoCapture,
    required this.onCancel,
  });

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  late CameraController _cameraController;
  late Future<void> _initializeCameraFuture;
  bool _isCapturing = false;

  @override
  void initState() {
    super.initState();
    _initializeCameraFuture = _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      final frontCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      _cameraController = CameraController(frontCamera, ResolutionPreset.high);

      await _cameraController.initialize();
      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not start the camera. ${friendlyErrorMessage(e)}',
            ),
          ),
        );
        widget.onCancel();
      }
    }
  }

  /// Capture photo (mock/Azure will handle face detection)
  Future<void> _capturePhoto() async {
    if (_isCapturing || !_cameraController.value.isInitialized) return;

    try {
      setState(() => _isCapturing = true);

      // Capture image
      final image = await _cameraController.takePicture();

      // Pass to parent - mock will handle detection
      if (mounted) {
        widget.onPhotoCapture(XFile(image.path));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not capture the photo. ${friendlyErrorMessage(e)}',
            ),
          ),
        );
      }
      setState(() => _isCapturing = false);
    }
  }

  @override
  void dispose() {
    _cameraController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isCheckingIn ? 'Check In' : 'Check Out'),
        centerTitle: true,
      ),
      body: FutureBuilder<void>(
        future: _initializeCameraFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done) {
            return Stack(
              children: [
                // Camera preview
                CameraPreview(_cameraController),

                // Instructions overlay (dark by intent: legible over video).
                Positioned(
                  top: 20,
                  left: 20,
                  right: 20,
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: const Text(
                      'Position your face in the center and look at the camera',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),

                // Face detection frame.
                Positioned(
                  top: 100,
                  left: 40,
                  right: 40,
                  child: Container(
                    width: 200,
                    height: 250,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 3),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                  ),
                ),

                // Bottom buttons
                Positioned(
                  bottom: 30,
                  left: 20,
                  right: 20,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      // Cancel button
                      FloatingActionButton(
                        onPressed: widget.onCancel,
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                        child: const Icon(Icons.close),
                      ),

                      // Capture button
                      FloatingActionButton.large(
                        onPressed: _isCapturing ? null : _capturePhoto,
                        backgroundColor: _isCapturing
                            ? Theme.of(context).disabledColor
                            : Theme.of(context).colorScheme.primary,
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onPrimary,
                        child: _isCapturing
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.camera_alt, size: 32),
                      ),
                    ],
                  ),
                ),
              ],
            );
          } else if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  friendlyErrorMessage(
                    snapshot.error ?? 'Camera failed to start.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          } else {
            return const Center(child: CircularProgressIndicator());
          }
        },
      ),
    );
  }
}
