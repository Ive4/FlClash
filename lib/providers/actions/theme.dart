part of '../action.dart';

@Riverpod(keepAlive: true)
class ThemeAction extends _$ThemeAction {
  @override
  void build() {}

  void updateBrightness() {
    runAfterFrame(() {
      ref.read(systemBrightnessProvider.notifier).value =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
    });
  }

  void updateViewSize(Size size) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (size.isEmpty && ref.read(windowReleasedProvider)) {
        return;
      }
      ref.read(viewSizeProvider.notifier).value = size;
    });
  }
}
