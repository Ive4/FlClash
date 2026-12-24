// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../tailnet.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(enabledTailscales)
final enabledTailscalesProvider = EnabledTailscalesProvider._();

final class EnabledTailscalesProvider
    extends
        $FunctionalProvider<List<Tailscale>, List<Tailscale>, List<Tailscale>>
    with $Provider<List<Tailscale>> {
  EnabledTailscalesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'enabledTailscalesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$enabledTailscalesHash();

  @$internal
  @override
  $ProviderElement<List<Tailscale>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<Tailscale> create(Ref ref) {
    return enabledTailscales(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<Tailscale> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<Tailscale>>(value),
    );
  }
}

String _$enabledTailscalesHash() => r'3b8e6a7683e1fd7780db878a4f5ddc54e67ce88b';

@ProviderFor(tailnetAccount)
final tailnetAccountProvider = TailnetAccountFamily._();

final class TailnetAccountProvider
    extends $FunctionalProvider<Tailscale?, Tailscale?, Tailscale?>
    with $Provider<Tailscale?> {
  TailnetAccountProvider._({
    required TailnetAccountFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tailnetAccountProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetAccountHash();

  @override
  String toString() {
    return r'tailnetAccountProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<Tailscale?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Tailscale? create(Ref ref) {
    final argument = this.argument as String;
    return tailnetAccount(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Tailscale? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Tailscale?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetAccountProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetAccountHash() => r'86fffb826722045d6e5fc653e276b652ec619289';

final class TailnetAccountFamily extends $Family
    with $FunctionalFamilyOverride<Tailscale?, String> {
  TailnetAccountFamily._()
    : super(
        retry: null,
        name: r'tailnetAccountProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TailnetAccountProvider call(String accountId) =>
      TailnetAccountProvider._(argument: accountId, from: this);

  @override
  String toString() => r'tailnetAccountProvider';
}

@ProviderFor(tailnetEnabled)
final tailnetEnabledProvider = TailnetEnabledProvider._();

final class TailnetEnabledProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetEnabledProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetEnabledHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetEnabled(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetEnabledHash() => r'12d6182608efb4e7a127bac4c72776e24dd3fe18';

/// The outbounds the Core adds for the joined networks.

@ProviderFor(meshOutbounds)
final meshOutboundsProvider = MeshOutboundsProvider._();

/// The outbounds the Core adds for the joined networks.

final class MeshOutboundsProvider
    extends $FunctionalProvider<List<String>, List<String>, List<String>>
    with $Provider<List<String>> {
  /// The outbounds the Core adds for the joined networks.
  MeshOutboundsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'meshOutboundsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$meshOutboundsHash();

  @$internal
  @override
  $ProviderElement<List<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<String> create(Ref ref) {
    return meshOutbounds(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$meshOutboundsHash() => r'471cbfb5dd449bf520e0484c421f332110201eab';

@ProviderFor(ruleBaseTargets)
final ruleBaseTargetsProvider = RuleBaseTargetsProvider._();

final class RuleBaseTargetsProvider
    extends $FunctionalProvider<List<String>, List<String>, List<String>>
    with $Provider<List<String>> {
  RuleBaseTargetsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ruleBaseTargetsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ruleBaseTargetsHash();

  @$internal
  @override
  $ProviderElement<List<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<String> create(Ref ref) {
    return ruleBaseTargets(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$ruleBaseTargetsHash() => r'7db071bb11a2d79ce95a48f428cc3da193d6364e';

@ProviderFor(tailnetDefaultHostname)
final tailnetDefaultHostnameProvider = TailnetDefaultHostnameProvider._();

final class TailnetDefaultHostnameProvider
    extends $FunctionalProvider<AsyncValue<String>, String, FutureOr<String>>
    with $FutureModifier<String>, $FutureProvider<String> {
  TailnetDefaultHostnameProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetDefaultHostnameProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetDefaultHostnameHash();

  @$internal
  @override
  $FutureProviderElement<String> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String> create(Ref ref) {
    return tailnetDefaultHostname(ref);
  }
}

String _$tailnetDefaultHostnameHash() =>
    r'f40ee5238b95e9bfe3168ec16d2465c9dcc6f0f1';

@ProviderFor(tailnetAppliedFor)
final tailnetAppliedForProvider = TailnetAppliedForFamily._();

final class TailnetAppliedForProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetAppliedForProvider._({
    required TailnetAppliedForFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tailnetAppliedForProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetAppliedForHash();

  @override
  String toString() {
    return r'tailnetAppliedForProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as String;
    return tailnetAppliedFor(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetAppliedForProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetAppliedForHash() => r'4e299dcdea5e02baf5620fc53ffc7b86304f806c';

final class TailnetAppliedForFamily extends $Family
    with $FunctionalFamilyOverride<bool, String> {
  TailnetAppliedForFamily._()
    : super(
        retry: null,
        name: r'tailnetAppliedForProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TailnetAppliedForProvider call(String accountId) =>
      TailnetAppliedForProvider._(argument: accountId, from: this);

  @override
  String toString() => r'tailnetAppliedForProvider';
}

@ProviderFor(tailnetApplied)
final tailnetAppliedProvider = TailnetAppliedProvider._();

final class TailnetAppliedProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetAppliedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetAppliedProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetAppliedHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetApplied(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetAppliedHash() => r'872743374eea1cbad92572ccf835c2067c3b407c';

@ProviderFor(tailnetStatusFor)
final tailnetStatusForProvider = TailnetStatusForFamily._();

final class TailnetStatusForProvider
    extends
        $FunctionalProvider<
          AsyncValue<MeshStatus?>,
          MeshStatus?,
          Stream<MeshStatus?>
        >
    with $FutureModifier<MeshStatus?>, $StreamProvider<MeshStatus?> {
  TailnetStatusForProvider._({
    required TailnetStatusForFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tailnetStatusForProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetStatusForHash();

  @override
  String toString() {
    return r'tailnetStatusForProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<MeshStatus?> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<MeshStatus?> create(Ref ref) {
    final argument = this.argument as String;
    return tailnetStatusFor(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetStatusForProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetStatusForHash() => r'93f1a694ae14b7085d5c46438c92c55b10b613dd';

final class TailnetStatusForFamily extends $Family
    with $FunctionalFamilyOverride<Stream<MeshStatus?>, String> {
  TailnetStatusForFamily._()
    : super(
        retry: null,
        name: r'tailnetStatusForProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TailnetStatusForProvider call(String accountId) =>
      TailnetStatusForProvider._(argument: accountId, from: this);

  @override
  String toString() => r'tailnetStatusForProvider';
}

@ProviderFor(tailnetStatus)
final tailnetStatusProvider = TailnetStatusProvider._();

final class TailnetStatusProvider
    extends
        $FunctionalProvider<
          AsyncValue<MeshStatus?>,
          MeshStatus?,
          Stream<MeshStatus?>
        >
    with $FutureModifier<MeshStatus?>, $StreamProvider<MeshStatus?> {
  TailnetStatusProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetStatusProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetStatusHash();

  @$internal
  @override
  $StreamProviderElement<MeshStatus?> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<MeshStatus?> create(Ref ref) {
    return tailnetStatus(ref);
  }
}

String _$tailnetStatusHash() => r'81efd03379b17f9d41c9f9fae8cfbe32fdc0075f';

@ProviderFor(TailnetSignInFor)
final tailnetSignInForProvider = TailnetSignInForFamily._();

final class TailnetSignInForProvider
    extends $NotifierProvider<TailnetSignInFor, bool> {
  TailnetSignInForProvider._({
    required TailnetSignInForFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tailnetSignInForProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetSignInForHash();

  @override
  String toString() {
    return r'tailnetSignInForProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  TailnetSignInFor create() => TailnetSignInFor();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetSignInForProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetSignInForHash() => r'46fdfb9c71b920d0c8143598c6302130340e1285';

final class TailnetSignInForFamily extends $Family
    with $ClassFamilyOverride<TailnetSignInFor, bool, bool, bool, String> {
  TailnetSignInForFamily._()
    : super(
        retry: null,
        name: r'tailnetSignInForProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  TailnetSignInForProvider call(String accountId) =>
      TailnetSignInForProvider._(argument: accountId, from: this);

  @override
  String toString() => r'tailnetSignInForProvider';
}

abstract class _$TailnetSignInFor extends $Notifier<bool> {
  late final _$args = ref.$arg as String;
  String get accountId => _$args;

  bool build(String accountId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

@ProviderFor(TailnetSignIn)
final tailnetSignInProvider = TailnetSignInProvider._();

final class TailnetSignInProvider
    extends $NotifierProvider<TailnetSignIn, bool> {
  TailnetSignInProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetSignInProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetSignInHash();

  @$internal
  @override
  TailnetSignIn create() => TailnetSignIn();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetSignInHash() => r'b0d2a4d62db1caf63fd18169c38ae7d1cb8702a7';

abstract class _$TailnetSignIn extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(TailnetExitFor)
final tailnetExitForProvider = TailnetExitForFamily._();

final class TailnetExitForProvider
    extends $NotifierProvider<TailnetExitFor, String?> {
  TailnetExitForProvider._({
    required TailnetExitForFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tailnetExitForProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetExitForHash();

  @override
  String toString() {
    return r'tailnetExitForProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  TailnetExitFor create() => TailnetExitFor();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetExitForProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetExitForHash() => r'df1b7e5b71c249b61829eb23a94028e4c2097ef6';

final class TailnetExitForFamily extends $Family
    with
        $ClassFamilyOverride<
          TailnetExitFor,
          String?,
          String?,
          String?,
          String
        > {
  TailnetExitForFamily._()
    : super(
        retry: null,
        name: r'tailnetExitForProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  TailnetExitForProvider call(String accountId) =>
      TailnetExitForProvider._(argument: accountId, from: this);

  @override
  String toString() => r'tailnetExitForProvider';
}

abstract class _$TailnetExitFor extends $Notifier<String?> {
  late final _$args = ref.$arg as String;
  String get accountId => _$args;

  String? build(String accountId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

@ProviderFor(TailnetExit)
final tailnetExitProvider = TailnetExitProvider._();

final class TailnetExitProvider
    extends $NotifierProvider<TailnetExit, String?> {
  TailnetExitProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetExitProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetExitHash();

  @$internal
  @override
  TailnetExit create() => TailnetExit();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$tailnetExitHash() => r'e67370edeba55d439e3213e41de045c8deee07d5';

abstract class _$TailnetExit extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(tailnetPhaseFor)
final tailnetPhaseForProvider = TailnetPhaseForFamily._();

final class TailnetPhaseForProvider
    extends $FunctionalProvider<TailnetPhase, TailnetPhase, TailnetPhase>
    with $Provider<TailnetPhase> {
  TailnetPhaseForProvider._({
    required TailnetPhaseForFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tailnetPhaseForProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetPhaseForHash();

  @override
  String toString() {
    return r'tailnetPhaseForProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<TailnetPhase> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TailnetPhase create(Ref ref) {
    final argument = this.argument as String;
    return tailnetPhaseFor(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TailnetPhase value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TailnetPhase>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetPhaseForProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetPhaseForHash() => r'f03fa4b52b93fc0c2deae30354cbb279ea706adb';

final class TailnetPhaseForFamily extends $Family
    with $FunctionalFamilyOverride<TailnetPhase, String> {
  TailnetPhaseForFamily._()
    : super(
        retry: null,
        name: r'tailnetPhaseForProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TailnetPhaseForProvider call(String accountId) =>
      TailnetPhaseForProvider._(argument: accountId, from: this);

  @override
  String toString() => r'tailnetPhaseForProvider';
}

@ProviderFor(tailnetPhase)
final tailnetPhaseProvider = TailnetPhaseProvider._();

final class TailnetPhaseProvider
    extends $FunctionalProvider<TailnetPhase, TailnetPhase, TailnetPhase>
    with $Provider<TailnetPhase> {
  TailnetPhaseProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetPhaseProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetPhaseHash();

  @$internal
  @override
  $ProviderElement<TailnetPhase> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TailnetPhase create(Ref ref) {
    return tailnetPhase(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TailnetPhase value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TailnetPhase>(value),
    );
  }
}

String _$tailnetPhaseHash() => r'ffbf8bfc4863c7a8a406d33df165cceb382aa6ab';

@ProviderFor(tailnetLiveFor)
final tailnetLiveForProvider = TailnetLiveForFamily._();

final class TailnetLiveForProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetLiveForProvider._({
    required TailnetLiveForFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tailnetLiveForProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetLiveForHash();

  @override
  String toString() {
    return r'tailnetLiveForProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as String;
    return tailnetLiveFor(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetLiveForProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetLiveForHash() => r'a56fe64046475162a2389ec15594f7bddea36ded';

final class TailnetLiveForFamily extends $Family
    with $FunctionalFamilyOverride<bool, String> {
  TailnetLiveForFamily._()
    : super(
        retry: null,
        name: r'tailnetLiveForProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TailnetLiveForProvider call(String accountId) =>
      TailnetLiveForProvider._(argument: accountId, from: this);

  @override
  String toString() => r'tailnetLiveForProvider';
}

@ProviderFor(tailnetLive)
final tailnetLiveProvider = TailnetLiveProvider._();

final class TailnetLiveProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetLiveProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetLiveProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetLiveHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetLive(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetLiveHash() => r'89c79b305637353248ce1918c451a780400e79d2';
