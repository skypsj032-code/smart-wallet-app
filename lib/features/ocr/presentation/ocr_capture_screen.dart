import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/platform/ocr_platform_support.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../application/ocr_capture_provider.dart';

class OcrCaptureScreen extends ConsumerStatefulWidget {
  const OcrCaptureScreen({super.key});

  @override
  ConsumerState<OcrCaptureScreen> createState() => _OcrCaptureScreenState();
}

class _OcrCaptureScreenState extends ConsumerState<OcrCaptureScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initializing = true;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (isOcrPlatformSupported) {
      _setupCamera();
      return;
    }

    _initializing = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      controller.pausePreview();
    } else if (state == AppLifecycleState.resumed) {
      controller.resumePreview();
    }
  }

  Future<void> _setupCamera() async {
    try {
      final cameras = await availableCameras();
      final backCamera = cameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );

      if (!mounted) return;
      if (backCamera.isEmpty) {
        setState(() {
          _cameraError = '후면 카메라가 필요합니다.';
          _initializing = false;
        });
        return;
      }

      final controller = CameraController(
        backCamera.first,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cameraError = '카메라를 열 수 없어요.';
        _initializing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isOcrPlatformSupported) {
      return const _UnsupportedOcrCaptureScreen();
    }

    final draft = ref.watch(ocrCaptureProvider);
    final isBusy = draft.isRestoring || draft.status == OcrFlowStatus.capturing;
    final hasDraft = draft.hasImage ||
        draft.hasRawText ||
        draft.hasParsedStoreName ||
        draft.hasParsedAmount;
    final canOpenReview = !isBusy &&
        (draft.status == OcrFlowStatus.reviewRequired ||
            draft.status == OcrFlowStatus.failed ||
            draft.hasRawText ||
            draft.hasParsedStoreName ||
            draft.hasParsedAmount);
    final canRetrySavedCapture = !isBusy && draft.hasImage;

    final message = draft.errorMessage ??
        (isBusy
            ? '영수증 읽는 중…'
            : canOpenReview
                ? '확인할 영수증이 있어요.'
                : _cameraError == null
                    ? '영수증을 테두리 안에 맞춰 주세요.'
                    : null);

    return AppScaffold(
      title: '영수증 스캔',
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: ColoredBox(
                  color: Colors.black,
                  child: _initializing
                      ? const Center(child: CircularProgressIndicator())
                      : _cameraError != null
                          ? _CameraMessage(
                              icon: Icons.videocam_off_outlined,
                              message: _cameraError!,
                            )
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                CameraPreview(_controller!),
                                const Center(
                                  child: FractionallySizedBox(
                                    widthFactor: 0.8,
                                    heightFactor: 0.48,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        border: Border.fromBorderSide(
                                          BorderSide(
                                              color: Colors.white70, width: 2),
                                        ),
                                        borderRadius: BorderRadius.all(
                                            Radius.circular(20)),
                                      ),
                                    ),
                                  ),
                                ),
                                if (isBusy)
                                  const ColoredBox(
                                    color: Color(0x66000000),
                                    child: Center(
                                      child: CircularProgressIndicator(
                                          color: Colors.white),
                                    ),
                                  ),
                              ],
                            ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (message != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (canOpenReview)
              FilledButton.icon(
                onPressed: _openReview,
                icon: const Icon(Icons.edit_note_outlined),
                label: Text(
                  draft.status == OcrFlowStatus.failed && !draft.hasRawText
                      ? '영수증 정보 입력'
                      : '검토하기',
                ),
              )
            else
              FilledButton.icon(
                onPressed: _initializing || _cameraError != null || isBusy
                    ? null
                    : () => _takePhoto(draft, hasDraft: hasDraft),
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(hasDraft ? '다시 촬영' : '영수증 촬영'),
              ),
            if (hasDraft && !isBusy)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.sm,
                children: [
                  if (canOpenReview && !_initializing && _cameraError == null)
                    TextButton(
                      onPressed: () => _takePhoto(draft, hasDraft: hasDraft),
                      child: const Text('다시 촬영'),
                    ),
                  if (canRetrySavedCapture)
                    TextButton(
                      onPressed: () => _retryPhoto(draft),
                      child: const Text('다시 인식'),
                    ),
                  TextButton(
                    onPressed: () =>
                        ref.read(ocrCaptureProvider.notifier).reset(),
                    child: const Text('초안 삭제'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _takePhoto(OcrDraftState draft, {required bool hasDraft}) async {
    if (hasDraft) {
      final confirmed = await _confirmReplaceDraft(action: '다시 촬영');
      if (!confirmed ||
          !mounted ||
          !identical(draft, ref.read(ocrCaptureProvider))) {
        return;
      }
    }
    final controller = ref.read(ocrCaptureProvider.notifier);
    final camera = _controller!;
    await controller.runCaptureFlow(
      captureImage: () async => (await camera.takePicture()).path,
    );
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final latestDraft = ref.read(ocrCaptureProvider);
    if (latestDraft.status == OcrFlowStatus.reviewRequired ||
        latestDraft.hasRawText ||
        latestDraft.hasParsedStoreName ||
        latestDraft.hasParsedAmount) {
      _openReview();
    }
  }

  Future<void> _retryPhoto(OcrDraftState draft) async {
    if (draft.hasRawText || draft.hasParsedStoreName || draft.hasParsedAmount) {
      final confirmed = await _confirmReplaceDraft();
      if (!confirmed ||
          !mounted ||
          !identical(draft, ref.read(ocrCaptureProvider))) {
        return;
      }
    }
    await ref.read(ocrCaptureProvider.notifier).retryFromCapturedImage();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final latestDraft = ref.read(ocrCaptureProvider);
    if (latestDraft.status == OcrFlowStatus.reviewRequired ||
        latestDraft.hasRawText ||
        latestDraft.hasParsedAmount) {
      _openReview();
    }
  }

  void _openReview() {
    final router = GoRouter.of(context);
    // Replace the camera while reviewing so the camera controller is released.
    if (router.canPop()) {
      router.pushReplacement('/ocr-review');
    } else {
      router.go('/ocr-review');
    }
  }

  Future<bool> _confirmReplaceDraft({String action = '다시 인식'}) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('기존 영수증 초안을 바꿀까요?'),
            content: const Text('상호, 금액 등 수정한 내용이 바뀔 수 있어요.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('초안 유지'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }
}

class _CameraMessage extends StatelessWidget {
  const _CameraMessage({
    required this.icon,
    required this.message,
  });

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white70, size: 36),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              style: const TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _UnsupportedOcrCaptureScreen extends StatelessWidget {
  const _UnsupportedOcrCaptureScreen();

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: '영수증 스캔',
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Text(
                  '영수증 스캔은 Android와 iOS에서 쓸 수 있어요.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () => context.push('/quick-entry'),
              icon: const Icon(Icons.keyboard_alt_outlined),
              label: const Text('직접 입력'),
            ),
          ],
        ),
      ),
    );
  }
}
