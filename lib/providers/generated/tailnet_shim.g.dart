// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../tailnet_shim.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(tailscaleShimInstaller)
final tailscaleShimInstallerProvider = TailscaleShimInstallerProvider._();

final class TailscaleShimInstallerProvider
    extends
        $FunctionalProvider<
          TailscaleShimInstaller?,
          TailscaleShimInstaller?,
          TailscaleShimInstaller?
        >
    with $Provider<TailscaleShimInstaller?> {
  TailscaleShimInstallerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailscaleShimInstallerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailscaleShimInstallerHash();

  @$internal
  @override
  $ProviderElement<TailscaleShimInstaller?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  TailscaleShimInstaller? create(Ref ref) {
    return tailscaleShimInstaller(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TailscaleShimInstaller? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TailscaleShimInstaller?>(value),
    );
  }
}

String _$tailscaleShimInstallerHash() =>
    r'83e2d75a00f68a3323b5d27e8e2e4a1990435b59';

@ProviderFor(TailscaleShimState)
final tailscaleShimStateProvider = TailscaleShimStateProvider._();

final class TailscaleShimStateProvider
    extends $AsyncNotifierProvider<TailscaleShimState, TailscaleShimCheck> {
  TailscaleShimStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailscaleShimStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailscaleShimStateHash();

  @$internal
  @override
  TailscaleShimState create() => TailscaleShimState();
}

String _$tailscaleShimStateHash() =>
    r'83ea0b40b5f326552d1e5d7a6d4b75a552ac63ed';

abstract class _$TailscaleShimState extends $AsyncNotifier<TailscaleShimCheck> {
  FutureOr<TailscaleShimCheck> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<TailscaleShimCheck>, TailscaleShimCheck>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<TailscaleShimCheck>, TailscaleShimCheck>,
              AsyncValue<TailscaleShimCheck>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
