// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of '../app_proxy.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AppProxyTarget {

 AppProxyTargetKind get kind; int? get profileId; String get name; String get fingerprint;
/// Create a copy of AppProxyTarget
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppProxyTargetCopyWith<AppProxyTarget> get copyWith => _$AppProxyTargetCopyWithImpl<AppProxyTarget>(this as AppProxyTarget, _$identity);

  /// Serializes this AppProxyTarget to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AppProxyTarget;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppProxyTarget&&(identical(other.kind, _this.kind) || other.kind == _this.kind)&&(identical(other.profileId, _this.profileId) || other.profileId == _this.profileId)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.fingerprint, _this.fingerprint) || other.fingerprint == _this.fingerprint));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppProxyTarget;
  return Object.hash(runtimeType,_this.kind,_this.profileId,_this.name,_this.fingerprint);
}

@override
String toString() {
  final _this = this as AppProxyTarget;
  return 'AppProxyTarget(kind: ${_this.kind}, profileId: ${_this.profileId}, name: ${_this.name}, fingerprint: ${_this.fingerprint})';
}


}

/// @nodoc
abstract mixin class $AppProxyTargetCopyWith<$Res>  {
  factory $AppProxyTargetCopyWith(AppProxyTarget value, $Res Function(AppProxyTarget) _then) = _$AppProxyTargetCopyWithImpl;
@useResult
$Res call({
 AppProxyTargetKind kind, int? profileId, String name, String fingerprint
});




}
/// @nodoc
class _$AppProxyTargetCopyWithImpl<$Res>
    implements $AppProxyTargetCopyWith<$Res> {
  _$AppProxyTargetCopyWithImpl(this._self, this._then);

  final AppProxyTarget _self;
  final $Res Function(AppProxyTarget) _then;

/// Create a copy of AppProxyTarget
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? kind = null,Object? profileId = freezed,Object? name = null,Object? fingerprint = null,}) {
  return _then(AppProxyTarget(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as AppProxyTargetKind,profileId: freezed == profileId ? _self.profileId : profileId // ignore: cast_nullable_to_non_nullable
as int?,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,fingerprint: null == fingerprint ? _self.fingerprint : fingerprint // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [AppProxyTarget].
extension AppProxyTargetPatterns on AppProxyTarget {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppProxyTarget value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppProxyTarget() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppProxyTarget value)  $default,){
final _that = this;
switch (_that) {
case _AppProxyTarget():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppProxyTarget value)?  $default,){
final _that = this;
switch (_that) {
case _AppProxyTarget() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( AppProxyTargetKind kind,  int? profileId,  String name,  String fingerprint)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppProxyTarget() when $default != null:
return $default(_that.kind,_that.profileId,_that.name,_that.fingerprint);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( AppProxyTargetKind kind,  int? profileId,  String name,  String fingerprint)  $default,) {final _that = this;
switch (_that) {
case _AppProxyTarget():
return $default(_that.kind,_that.profileId,_that.name,_that.fingerprint);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( AppProxyTargetKind kind,  int? profileId,  String name,  String fingerprint)?  $default,) {final _that = this;
switch (_that) {
case _AppProxyTarget() when $default != null:
return $default(_that.kind,_that.profileId,_that.name,_that.fingerprint);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AppProxyTarget extends AppProxyTarget {
  const _AppProxyTarget({this.kind = AppProxyTargetKind.follow, this.profileId, this.name = '', this.fingerprint = ''}): super._();
  factory _AppProxyTarget.fromJson(Map<String, dynamic> json) => _$AppProxyTargetFromJson(json);

@override@JsonKey() final  AppProxyTargetKind kind;
@override final  int? profileId;
@override@JsonKey() final  String name;
@override@JsonKey() final  String fingerprint;

/// Create a copy of AppProxyTarget
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppProxyTargetCopyWith<_AppProxyTarget> get copyWith => __$AppProxyTargetCopyWithImpl<_AppProxyTarget>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AppProxyTargetToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppProxyTarget&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.profileId, profileId) || other.profileId == profileId)&&(identical(other.name, name) || other.name == name)&&(identical(other.fingerprint, fingerprint) || other.fingerprint == fingerprint));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,kind,profileId,name,fingerprint);
}

@override
String toString() {
    return 'AppProxyTarget(kind: $kind, profileId: $profileId, name: $name, fingerprint: $fingerprint)';
}


}

/// @nodoc
abstract mixin class _$AppProxyTargetCopyWith<$Res> implements $AppProxyTargetCopyWith<$Res> {
  factory _$AppProxyTargetCopyWith(_AppProxyTarget value, $Res Function(_AppProxyTarget) _then) = __$AppProxyTargetCopyWithImpl;
@override @useResult
$Res call({
 AppProxyTargetKind kind, int? profileId, String name, String fingerprint
});




}
/// @nodoc
class __$AppProxyTargetCopyWithImpl<$Res>
    implements _$AppProxyTargetCopyWith<$Res> {
  __$AppProxyTargetCopyWithImpl(this._self, this._then);

  final _AppProxyTarget _self;
  final $Res Function(_AppProxyTarget) _then;

/// Create a copy of AppProxyTarget
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? kind = null,Object? profileId = freezed,Object? name = null,Object? fingerprint = null,}) {
  return _then(_AppProxyTarget(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as AppProxyTargetKind,profileId: freezed == profileId ? _self.profileId : profileId // ignore: cast_nullable_to_non_nullable
as int?,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,fingerprint: null == fingerprint ? _self.fingerprint : fingerprint // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}


/// @nodoc
mixin _$AppProxyCustomRule {

 AppProxyCustomRuleKind get kind; String get value; AppProxyTarget get target; bool get enabled;
/// Create a copy of AppProxyCustomRule
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppProxyCustomRuleCopyWith<AppProxyCustomRule> get copyWith => _$AppProxyCustomRuleCopyWithImpl<AppProxyCustomRule>(this as AppProxyCustomRule, _$identity);

  /// Serializes this AppProxyCustomRule to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AppProxyCustomRule;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppProxyCustomRule&&(identical(other.kind, _this.kind) || other.kind == _this.kind)&&(identical(other.value, _this.value) || other.value == _this.value)&&(identical(other.target, _this.target) || other.target == _this.target)&&(identical(other.enabled, _this.enabled) || other.enabled == _this.enabled));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppProxyCustomRule;
  return Object.hash(runtimeType,_this.kind,_this.value,_this.target,_this.enabled);
}

@override
String toString() {
  final _this = this as AppProxyCustomRule;
  return 'AppProxyCustomRule(kind: ${_this.kind}, value: ${_this.value}, target: ${_this.target}, enabled: ${_this.enabled})';
}


}

/// @nodoc
abstract mixin class $AppProxyCustomRuleCopyWith<$Res>  {
  factory $AppProxyCustomRuleCopyWith(AppProxyCustomRule value, $Res Function(AppProxyCustomRule) _then) = _$AppProxyCustomRuleCopyWithImpl;
@useResult
$Res call({
 AppProxyCustomRuleKind kind, String value, AppProxyTarget target, bool enabled
});


$AppProxyTargetCopyWith<$Res> get target;

}
/// @nodoc
class _$AppProxyCustomRuleCopyWithImpl<$Res>
    implements $AppProxyCustomRuleCopyWith<$Res> {
  _$AppProxyCustomRuleCopyWithImpl(this._self, this._then);

  final AppProxyCustomRule _self;
  final $Res Function(AppProxyCustomRule) _then;

/// Create a copy of AppProxyCustomRule
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? kind = null,Object? value = null,Object? target = null,Object? enabled = null,}) {
  return _then(AppProxyCustomRule(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as AppProxyCustomRuleKind,value: null == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as String,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as AppProxyTarget,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of AppProxyCustomRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyTargetCopyWith<$Res> get target {
  
  return $AppProxyTargetCopyWith<$Res>(_self.target, (value) {
    return _then(_self.copyWith(target: value));
  });
}
}


/// Adds pattern-matching-related methods to [AppProxyCustomRule].
extension AppProxyCustomRulePatterns on AppProxyCustomRule {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppProxyCustomRule value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppProxyCustomRule() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppProxyCustomRule value)  $default,){
final _that = this;
switch (_that) {
case _AppProxyCustomRule():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppProxyCustomRule value)?  $default,){
final _that = this;
switch (_that) {
case _AppProxyCustomRule() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( AppProxyCustomRuleKind kind,  String value,  AppProxyTarget target,  bool enabled)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppProxyCustomRule() when $default != null:
return $default(_that.kind,_that.value,_that.target,_that.enabled);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( AppProxyCustomRuleKind kind,  String value,  AppProxyTarget target,  bool enabled)  $default,) {final _that = this;
switch (_that) {
case _AppProxyCustomRule():
return $default(_that.kind,_that.value,_that.target,_that.enabled);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( AppProxyCustomRuleKind kind,  String value,  AppProxyTarget target,  bool enabled)?  $default,) {final _that = this;
switch (_that) {
case _AppProxyCustomRule() when $default != null:
return $default(_that.kind,_that.value,_that.target,_that.enabled);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AppProxyCustomRule implements AppProxyCustomRule {
  const _AppProxyCustomRule({required this.kind, required this.value, this.target = const AppProxyTarget(), this.enabled = true});
  factory _AppProxyCustomRule.fromJson(Map<String, dynamic> json) => _$AppProxyCustomRuleFromJson(json);

@override final  AppProxyCustomRuleKind kind;
@override final  String value;
@override@JsonKey() final  AppProxyTarget target;
@override@JsonKey() final  bool enabled;

/// Create a copy of AppProxyCustomRule
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppProxyCustomRuleCopyWith<_AppProxyCustomRule> get copyWith => __$AppProxyCustomRuleCopyWithImpl<_AppProxyCustomRule>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AppProxyCustomRuleToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppProxyCustomRule&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.value, value) || other.value == value)&&(identical(other.target, target) || other.target == target)&&(identical(other.enabled, enabled) || other.enabled == enabled));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,kind,value,target,enabled);
}

@override
String toString() {
    return 'AppProxyCustomRule(kind: $kind, value: $value, target: $target, enabled: $enabled)';
}


}

/// @nodoc
abstract mixin class _$AppProxyCustomRuleCopyWith<$Res> implements $AppProxyCustomRuleCopyWith<$Res> {
  factory _$AppProxyCustomRuleCopyWith(_AppProxyCustomRule value, $Res Function(_AppProxyCustomRule) _then) = __$AppProxyCustomRuleCopyWithImpl;
@override @useResult
$Res call({
 AppProxyCustomRuleKind kind, String value, AppProxyTarget target, bool enabled
});


@override $AppProxyTargetCopyWith<$Res> get target;

}
/// @nodoc
class __$AppProxyCustomRuleCopyWithImpl<$Res>
    implements _$AppProxyCustomRuleCopyWith<$Res> {
  __$AppProxyCustomRuleCopyWithImpl(this._self, this._then);

  final _AppProxyCustomRule _self;
  final $Res Function(_AppProxyCustomRule) _then;

/// Create a copy of AppProxyCustomRule
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? kind = null,Object? value = null,Object? target = null,Object? enabled = null,}) {
  return _then(_AppProxyCustomRule(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as AppProxyCustomRuleKind,value: null == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as String,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as AppProxyTarget,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of AppProxyCustomRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyTargetCopyWith<$Res> get target {
  
  return $AppProxyTargetCopyWith<$Res>(_self.target, (value) {
    return _then(_self.copyWith(target: value));
  });
}
}


/// @nodoc
mixin _$AppProxyRule {

 String get id; String get appKey; String get label; AppProxyMatchMode get matchMode; String? get matchDirectory; AppProxyTarget get target; AppProxyRouteMode get routeMode; bool get rejectMissing; bool get enabled; bool get udp; List<AppProxyCustomRule> get customRules;
/// Create a copy of AppProxyRule
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppProxyRuleCopyWith<AppProxyRule> get copyWith => _$AppProxyRuleCopyWithImpl<AppProxyRule>(this as AppProxyRule, _$identity);

  /// Serializes this AppProxyRule to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AppProxyRule;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppProxyRule&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.appKey, _this.appKey) || other.appKey == _this.appKey)&&(identical(other.label, _this.label) || other.label == _this.label)&&(identical(other.matchMode, _this.matchMode) || other.matchMode == _this.matchMode)&&(identical(other.matchDirectory, _this.matchDirectory) || other.matchDirectory == _this.matchDirectory)&&(identical(other.target, _this.target) || other.target == _this.target)&&(identical(other.routeMode, _this.routeMode) || other.routeMode == _this.routeMode)&&(identical(other.rejectMissing, _this.rejectMissing) || other.rejectMissing == _this.rejectMissing)&&(identical(other.enabled, _this.enabled) || other.enabled == _this.enabled)&&(identical(other.udp, _this.udp) || other.udp == _this.udp)&&const DeepCollectionEquality().equals(other.customRules, _this.customRules));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppProxyRule;
  return Object.hash(runtimeType,_this.id,_this.appKey,_this.label,_this.matchMode,_this.matchDirectory,_this.target,_this.routeMode,_this.rejectMissing,_this.enabled,_this.udp,const DeepCollectionEquality().hash(_this.customRules));
}

@override
String toString() {
  final _this = this as AppProxyRule;
  return 'AppProxyRule(id: ${_this.id}, appKey: ${_this.appKey}, label: ${_this.label}, matchMode: ${_this.matchMode}, matchDirectory: ${_this.matchDirectory}, target: ${_this.target}, routeMode: ${_this.routeMode}, rejectMissing: ${_this.rejectMissing}, enabled: ${_this.enabled}, udp: ${_this.udp}, customRules: ${_this.customRules})';
}


}

/// @nodoc
abstract mixin class $AppProxyRuleCopyWith<$Res>  {
  factory $AppProxyRuleCopyWith(AppProxyRule value, $Res Function(AppProxyRule) _then) = _$AppProxyRuleCopyWithImpl;
@useResult
$Res call({
 String id, String appKey, String label, AppProxyMatchMode matchMode, String? matchDirectory, AppProxyTarget target, AppProxyRouteMode routeMode, bool rejectMissing, bool enabled, bool udp, List<AppProxyCustomRule> customRules
});


$AppProxyTargetCopyWith<$Res> get target;

}
/// @nodoc
class _$AppProxyRuleCopyWithImpl<$Res>
    implements $AppProxyRuleCopyWith<$Res> {
  _$AppProxyRuleCopyWithImpl(this._self, this._then);

  final AppProxyRule _self;
  final $Res Function(AppProxyRule) _then;

/// Create a copy of AppProxyRule
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? appKey = null,Object? label = null,Object? matchMode = null,Object? matchDirectory = freezed,Object? target = null,Object? routeMode = null,Object? rejectMissing = null,Object? enabled = null,Object? udp = null,Object? customRules = null,}) {
  return _then(AppProxyRule(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,appKey: null == appKey ? _self.appKey : appKey // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,matchMode: null == matchMode ? _self.matchMode : matchMode // ignore: cast_nullable_to_non_nullable
as AppProxyMatchMode,matchDirectory: freezed == matchDirectory ? _self.matchDirectory : matchDirectory // ignore: cast_nullable_to_non_nullable
as String?,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as AppProxyTarget,routeMode: null == routeMode ? _self.routeMode : routeMode // ignore: cast_nullable_to_non_nullable
as AppProxyRouteMode,rejectMissing: null == rejectMissing ? _self.rejectMissing : rejectMissing // ignore: cast_nullable_to_non_nullable
as bool,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,udp: null == udp ? _self.udp : udp // ignore: cast_nullable_to_non_nullable
as bool,customRules: null == customRules ? _self.customRules : customRules // ignore: cast_nullable_to_non_nullable
as List<AppProxyCustomRule>,
  ));
}
/// Create a copy of AppProxyRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyTargetCopyWith<$Res> get target {
  
  return $AppProxyTargetCopyWith<$Res>(_self.target, (value) {
    return _then(_self.copyWith(target: value));
  });
}
}


/// Adds pattern-matching-related methods to [AppProxyRule].
extension AppProxyRulePatterns on AppProxyRule {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppProxyRule value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppProxyRule() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppProxyRule value)  $default,){
final _that = this;
switch (_that) {
case _AppProxyRule():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppProxyRule value)?  $default,){
final _that = this;
switch (_that) {
case _AppProxyRule() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String appKey,  String label,  AppProxyMatchMode matchMode,  String? matchDirectory,  AppProxyTarget target,  AppProxyRouteMode routeMode,  bool rejectMissing,  bool enabled,  bool udp,  List<AppProxyCustomRule> customRules)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppProxyRule() when $default != null:
return $default(_that.id,_that.appKey,_that.label,_that.matchMode,_that.matchDirectory,_that.target,_that.routeMode,_that.rejectMissing,_that.enabled,_that.udp,_that.customRules);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String appKey,  String label,  AppProxyMatchMode matchMode,  String? matchDirectory,  AppProxyTarget target,  AppProxyRouteMode routeMode,  bool rejectMissing,  bool enabled,  bool udp,  List<AppProxyCustomRule> customRules)  $default,) {final _that = this;
switch (_that) {
case _AppProxyRule():
return $default(_that.id,_that.appKey,_that.label,_that.matchMode,_that.matchDirectory,_that.target,_that.routeMode,_that.rejectMissing,_that.enabled,_that.udp,_that.customRules);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String appKey,  String label,  AppProxyMatchMode matchMode,  String? matchDirectory,  AppProxyTarget target,  AppProxyRouteMode routeMode,  bool rejectMissing,  bool enabled,  bool udp,  List<AppProxyCustomRule> customRules)?  $default,) {final _that = this;
switch (_that) {
case _AppProxyRule() when $default != null:
return $default(_that.id,_that.appKey,_that.label,_that.matchMode,_that.matchDirectory,_that.target,_that.routeMode,_that.rejectMissing,_that.enabled,_that.udp,_that.customRules);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AppProxyRule implements AppProxyRule {
  const _AppProxyRule({required this.id, required this.appKey, this.label = '', this.matchMode = AppProxyMatchMode.processName, this.matchDirectory, this.target = const AppProxyTarget(), this.routeMode = AppProxyRouteMode.followRules, this.rejectMissing = true, this.enabled = true, this.udp = true,  List<AppProxyCustomRule> customRules = const []}): _customRules = customRules;
  factory _AppProxyRule.fromJson(Map<String, dynamic> json) => _$AppProxyRuleFromJson(json);

@override final  String id;
@override final  String appKey;
@override@JsonKey() final  String label;
@override@JsonKey() final  AppProxyMatchMode matchMode;
@override final  String? matchDirectory;
@override@JsonKey() final  AppProxyTarget target;
@override@JsonKey() final  AppProxyRouteMode routeMode;
@override@JsonKey() final  bool rejectMissing;
@override@JsonKey() final  bool enabled;
@override@JsonKey() final  bool udp;
 final  List<AppProxyCustomRule> _customRules;
@override@JsonKey() List<AppProxyCustomRule> get customRules {
  if (_customRules is EqualUnmodifiableListView) return _customRules;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_customRules);
}


/// Create a copy of AppProxyRule
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppProxyRuleCopyWith<_AppProxyRule> get copyWith => __$AppProxyRuleCopyWithImpl<_AppProxyRule>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AppProxyRuleToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppProxyRule&&(identical(other.id, id) || other.id == id)&&(identical(other.appKey, appKey) || other.appKey == appKey)&&(identical(other.label, label) || other.label == label)&&(identical(other.matchMode, matchMode) || other.matchMode == matchMode)&&(identical(other.matchDirectory, matchDirectory) || other.matchDirectory == matchDirectory)&&(identical(other.target, target) || other.target == target)&&(identical(other.routeMode, routeMode) || other.routeMode == routeMode)&&(identical(other.rejectMissing, rejectMissing) || other.rejectMissing == rejectMissing)&&(identical(other.enabled, enabled) || other.enabled == enabled)&&(identical(other.udp, udp) || other.udp == udp)&&const DeepCollectionEquality().equals(other.customRules, _customRules));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,appKey,label,matchMode,matchDirectory,target,routeMode,rejectMissing,enabled,udp,const DeepCollectionEquality().hash(_customRules));
}

@override
String toString() {
    return 'AppProxyRule(id: $id, appKey: $appKey, label: $label, matchMode: $matchMode, matchDirectory: $matchDirectory, target: $target, routeMode: $routeMode, rejectMissing: $rejectMissing, enabled: $enabled, udp: $udp, customRules: $customRules)';
}


}

/// @nodoc
abstract mixin class _$AppProxyRuleCopyWith<$Res> implements $AppProxyRuleCopyWith<$Res> {
  factory _$AppProxyRuleCopyWith(_AppProxyRule value, $Res Function(_AppProxyRule) _then) = __$AppProxyRuleCopyWithImpl;
@override @useResult
$Res call({
 String id, String appKey, String label, AppProxyMatchMode matchMode, String? matchDirectory, AppProxyTarget target, AppProxyRouteMode routeMode, bool rejectMissing, bool enabled, bool udp, List<AppProxyCustomRule> customRules
});


@override $AppProxyTargetCopyWith<$Res> get target;

}
/// @nodoc
class __$AppProxyRuleCopyWithImpl<$Res>
    implements _$AppProxyRuleCopyWith<$Res> {
  __$AppProxyRuleCopyWithImpl(this._self, this._then);

  final _AppProxyRule _self;
  final $Res Function(_AppProxyRule) _then;

/// Create a copy of AppProxyRule
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? appKey = null,Object? label = null,Object? matchMode = null,Object? matchDirectory = freezed,Object? target = null,Object? routeMode = null,Object? rejectMissing = null,Object? enabled = null,Object? udp = null,Object? customRules = null,}) {
  return _then(_AppProxyRule(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,appKey: null == appKey ? _self.appKey : appKey // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,matchMode: null == matchMode ? _self.matchMode : matchMode // ignore: cast_nullable_to_non_nullable
as AppProxyMatchMode,matchDirectory: freezed == matchDirectory ? _self.matchDirectory : matchDirectory // ignore: cast_nullable_to_non_nullable
as String?,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as AppProxyTarget,routeMode: null == routeMode ? _self.routeMode : routeMode // ignore: cast_nullable_to_non_nullable
as AppProxyRouteMode,rejectMissing: null == rejectMissing ? _self.rejectMissing : rejectMissing // ignore: cast_nullable_to_non_nullable
as bool,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,udp: null == udp ? _self.udp : udp // ignore: cast_nullable_to_non_nullable
as bool,customRules: null == customRules ? _self._customRules : customRules // ignore: cast_nullable_to_non_nullable
as List<AppProxyCustomRule>,
  ));
}

/// Create a copy of AppProxyRule
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyTargetCopyWith<$Res> get target {
  
  return $AppProxyTargetCopyWith<$Res>(_self.target, (value) {
    return _then(_self.copyWith(target: value));
  });
}
}


/// @nodoc
mixin _$AppProxyDefaultOutbound {

 AppProxyTarget get target; AppProxyRouteMode get routeMode; bool get rejectMissing;
/// Create a copy of AppProxyDefaultOutbound
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppProxyDefaultOutboundCopyWith<AppProxyDefaultOutbound> get copyWith => _$AppProxyDefaultOutboundCopyWithImpl<AppProxyDefaultOutbound>(this as AppProxyDefaultOutbound, _$identity);

  /// Serializes this AppProxyDefaultOutbound to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AppProxyDefaultOutbound;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppProxyDefaultOutbound&&(identical(other.target, _this.target) || other.target == _this.target)&&(identical(other.routeMode, _this.routeMode) || other.routeMode == _this.routeMode)&&(identical(other.rejectMissing, _this.rejectMissing) || other.rejectMissing == _this.rejectMissing));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppProxyDefaultOutbound;
  return Object.hash(runtimeType,_this.target,_this.routeMode,_this.rejectMissing);
}

@override
String toString() {
  final _this = this as AppProxyDefaultOutbound;
  return 'AppProxyDefaultOutbound(target: ${_this.target}, routeMode: ${_this.routeMode}, rejectMissing: ${_this.rejectMissing})';
}


}

/// @nodoc
abstract mixin class $AppProxyDefaultOutboundCopyWith<$Res>  {
  factory $AppProxyDefaultOutboundCopyWith(AppProxyDefaultOutbound value, $Res Function(AppProxyDefaultOutbound) _then) = _$AppProxyDefaultOutboundCopyWithImpl;
@useResult
$Res call({
 AppProxyTarget target, AppProxyRouteMode routeMode, bool rejectMissing
});


$AppProxyTargetCopyWith<$Res> get target;

}
/// @nodoc
class _$AppProxyDefaultOutboundCopyWithImpl<$Res>
    implements $AppProxyDefaultOutboundCopyWith<$Res> {
  _$AppProxyDefaultOutboundCopyWithImpl(this._self, this._then);

  final AppProxyDefaultOutbound _self;
  final $Res Function(AppProxyDefaultOutbound) _then;

/// Create a copy of AppProxyDefaultOutbound
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? target = null,Object? routeMode = null,Object? rejectMissing = null,}) {
  return _then(AppProxyDefaultOutbound(
target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as AppProxyTarget,routeMode: null == routeMode ? _self.routeMode : routeMode // ignore: cast_nullable_to_non_nullable
as AppProxyRouteMode,rejectMissing: null == rejectMissing ? _self.rejectMissing : rejectMissing // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of AppProxyDefaultOutbound
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyTargetCopyWith<$Res> get target {
  
  return $AppProxyTargetCopyWith<$Res>(_self.target, (value) {
    return _then(_self.copyWith(target: value));
  });
}
}


/// Adds pattern-matching-related methods to [AppProxyDefaultOutbound].
extension AppProxyDefaultOutboundPatterns on AppProxyDefaultOutbound {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppProxyDefaultOutbound value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppProxyDefaultOutbound() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppProxyDefaultOutbound value)  $default,){
final _that = this;
switch (_that) {
case _AppProxyDefaultOutbound():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppProxyDefaultOutbound value)?  $default,){
final _that = this;
switch (_that) {
case _AppProxyDefaultOutbound() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( AppProxyTarget target,  AppProxyRouteMode routeMode,  bool rejectMissing)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppProxyDefaultOutbound() when $default != null:
return $default(_that.target,_that.routeMode,_that.rejectMissing);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( AppProxyTarget target,  AppProxyRouteMode routeMode,  bool rejectMissing)  $default,) {final _that = this;
switch (_that) {
case _AppProxyDefaultOutbound():
return $default(_that.target,_that.routeMode,_that.rejectMissing);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( AppProxyTarget target,  AppProxyRouteMode routeMode,  bool rejectMissing)?  $default,) {final _that = this;
switch (_that) {
case _AppProxyDefaultOutbound() when $default != null:
return $default(_that.target,_that.routeMode,_that.rejectMissing);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AppProxyDefaultOutbound implements AppProxyDefaultOutbound {
  const _AppProxyDefaultOutbound({this.target = const AppProxyTarget(), this.routeMode = AppProxyRouteMode.followRules, this.rejectMissing = true});
  factory _AppProxyDefaultOutbound.fromJson(Map<String, dynamic> json) => _$AppProxyDefaultOutboundFromJson(json);

@override@JsonKey() final  AppProxyTarget target;
@override@JsonKey() final  AppProxyRouteMode routeMode;
@override@JsonKey() final  bool rejectMissing;

/// Create a copy of AppProxyDefaultOutbound
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppProxyDefaultOutboundCopyWith<_AppProxyDefaultOutbound> get copyWith => __$AppProxyDefaultOutboundCopyWithImpl<_AppProxyDefaultOutbound>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AppProxyDefaultOutboundToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppProxyDefaultOutbound&&(identical(other.target, target) || other.target == target)&&(identical(other.routeMode, routeMode) || other.routeMode == routeMode)&&(identical(other.rejectMissing, rejectMissing) || other.rejectMissing == rejectMissing));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,target,routeMode,rejectMissing);
}

@override
String toString() {
    return 'AppProxyDefaultOutbound(target: $target, routeMode: $routeMode, rejectMissing: $rejectMissing)';
}


}

/// @nodoc
abstract mixin class _$AppProxyDefaultOutboundCopyWith<$Res> implements $AppProxyDefaultOutboundCopyWith<$Res> {
  factory _$AppProxyDefaultOutboundCopyWith(_AppProxyDefaultOutbound value, $Res Function(_AppProxyDefaultOutbound) _then) = __$AppProxyDefaultOutboundCopyWithImpl;
@override @useResult
$Res call({
 AppProxyTarget target, AppProxyRouteMode routeMode, bool rejectMissing
});


@override $AppProxyTargetCopyWith<$Res> get target;

}
/// @nodoc
class __$AppProxyDefaultOutboundCopyWithImpl<$Res>
    implements _$AppProxyDefaultOutboundCopyWith<$Res> {
  __$AppProxyDefaultOutboundCopyWithImpl(this._self, this._then);

  final _AppProxyDefaultOutbound _self;
  final $Res Function(_AppProxyDefaultOutbound) _then;

/// Create a copy of AppProxyDefaultOutbound
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? target = null,Object? routeMode = null,Object? rejectMissing = null,}) {
  return _then(_AppProxyDefaultOutbound(
target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as AppProxyTarget,routeMode: null == routeMode ? _self.routeMode : routeMode // ignore: cast_nullable_to_non_nullable
as AppProxyRouteMode,rejectMissing: null == rejectMissing ? _self.rejectMissing : rejectMissing // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of AppProxyDefaultOutbound
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyTargetCopyWith<$Res> get target {
  
  return $AppProxyTargetCopyWith<$Res>(_self.target, (value) {
    return _then(_self.copyWith(target: value));
  });
}
}


/// @nodoc
mixin _$AppProxyScope {

 List<AppProxyRule> get rules; AppProxyDefaultOutbound get defaultOutbound;
/// Create a copy of AppProxyScope
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppProxyScopeCopyWith<AppProxyScope> get copyWith => _$AppProxyScopeCopyWithImpl<AppProxyScope>(this as AppProxyScope, _$identity);

  /// Serializes this AppProxyScope to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AppProxyScope;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppProxyScope&&const DeepCollectionEquality().equals(other.rules, _this.rules)&&(identical(other.defaultOutbound, _this.defaultOutbound) || other.defaultOutbound == _this.defaultOutbound));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppProxyScope;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.rules),_this.defaultOutbound);
}

@override
String toString() {
  final _this = this as AppProxyScope;
  return 'AppProxyScope(rules: ${_this.rules}, defaultOutbound: ${_this.defaultOutbound})';
}


}

/// @nodoc
abstract mixin class $AppProxyScopeCopyWith<$Res>  {
  factory $AppProxyScopeCopyWith(AppProxyScope value, $Res Function(AppProxyScope) _then) = _$AppProxyScopeCopyWithImpl;
@useResult
$Res call({
 List<AppProxyRule> rules, AppProxyDefaultOutbound defaultOutbound
});


$AppProxyDefaultOutboundCopyWith<$Res> get defaultOutbound;

}
/// @nodoc
class _$AppProxyScopeCopyWithImpl<$Res>
    implements $AppProxyScopeCopyWith<$Res> {
  _$AppProxyScopeCopyWithImpl(this._self, this._then);

  final AppProxyScope _self;
  final $Res Function(AppProxyScope) _then;

/// Create a copy of AppProxyScope
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? rules = null,Object? defaultOutbound = null,}) {
  return _then(AppProxyScope(
rules: null == rules ? _self.rules : rules // ignore: cast_nullable_to_non_nullable
as List<AppProxyRule>,defaultOutbound: null == defaultOutbound ? _self.defaultOutbound : defaultOutbound // ignore: cast_nullable_to_non_nullable
as AppProxyDefaultOutbound,
  ));
}
/// Create a copy of AppProxyScope
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyDefaultOutboundCopyWith<$Res> get defaultOutbound {
  
  return $AppProxyDefaultOutboundCopyWith<$Res>(_self.defaultOutbound, (value) {
    return _then(_self.copyWith(defaultOutbound: value));
  });
}
}


/// Adds pattern-matching-related methods to [AppProxyScope].
extension AppProxyScopePatterns on AppProxyScope {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppProxyScope value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppProxyScope() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppProxyScope value)  $default,){
final _that = this;
switch (_that) {
case _AppProxyScope():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppProxyScope value)?  $default,){
final _that = this;
switch (_that) {
case _AppProxyScope() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<AppProxyRule> rules,  AppProxyDefaultOutbound defaultOutbound)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppProxyScope() when $default != null:
return $default(_that.rules,_that.defaultOutbound);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<AppProxyRule> rules,  AppProxyDefaultOutbound defaultOutbound)  $default,) {final _that = this;
switch (_that) {
case _AppProxyScope():
return $default(_that.rules,_that.defaultOutbound);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<AppProxyRule> rules,  AppProxyDefaultOutbound defaultOutbound)?  $default,) {final _that = this;
switch (_that) {
case _AppProxyScope() when $default != null:
return $default(_that.rules,_that.defaultOutbound);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AppProxyScope implements AppProxyScope {
  const _AppProxyScope({ List<AppProxyRule> rules = const [], this.defaultOutbound = const AppProxyDefaultOutbound()}): _rules = rules;
  factory _AppProxyScope.fromJson(Map<String, dynamic> json) => _$AppProxyScopeFromJson(json);

 final  List<AppProxyRule> _rules;
@override@JsonKey() List<AppProxyRule> get rules {
  if (_rules is EqualUnmodifiableListView) return _rules;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_rules);
}

@override@JsonKey() final  AppProxyDefaultOutbound defaultOutbound;

/// Create a copy of AppProxyScope
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppProxyScopeCopyWith<_AppProxyScope> get copyWith => __$AppProxyScopeCopyWithImpl<_AppProxyScope>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AppProxyScopeToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppProxyScope&&const DeepCollectionEquality().equals(other.rules, _rules)&&(identical(other.defaultOutbound, defaultOutbound) || other.defaultOutbound == defaultOutbound));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_rules),defaultOutbound);
}

@override
String toString() {
    return 'AppProxyScope(rules: $rules, defaultOutbound: $defaultOutbound)';
}


}

/// @nodoc
abstract mixin class _$AppProxyScopeCopyWith<$Res> implements $AppProxyScopeCopyWith<$Res> {
  factory _$AppProxyScopeCopyWith(_AppProxyScope value, $Res Function(_AppProxyScope) _then) = __$AppProxyScopeCopyWithImpl;
@override @useResult
$Res call({
 List<AppProxyRule> rules, AppProxyDefaultOutbound defaultOutbound
});


@override $AppProxyDefaultOutboundCopyWith<$Res> get defaultOutbound;

}
/// @nodoc
class __$AppProxyScopeCopyWithImpl<$Res>
    implements _$AppProxyScopeCopyWith<$Res> {
  __$AppProxyScopeCopyWithImpl(this._self, this._then);

  final _AppProxyScope _self;
  final $Res Function(_AppProxyScope) _then;

/// Create a copy of AppProxyScope
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? rules = null,Object? defaultOutbound = null,}) {
  return _then(_AppProxyScope(
rules: null == rules ? _self._rules : rules // ignore: cast_nullable_to_non_nullable
as List<AppProxyRule>,defaultOutbound: null == defaultOutbound ? _self.defaultOutbound : defaultOutbound // ignore: cast_nullable_to_non_nullable
as AppProxyDefaultOutbound,
  ));
}

/// Create a copy of AppProxyScope
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyDefaultOutboundCopyWith<$Res> get defaultOutbound {
  
  return $AppProxyDefaultOutboundCopyWith<$Res>(_self.defaultOutbound, (value) {
    return _then(_self.copyWith(defaultOutbound: value));
  });
}
}


/// @nodoc
mixin _$AppProxyProps {

 AppProxyMode get mode; AppProxyScope get globalScope; Map<String, AppProxyScope> get profileScopes;
/// Create a copy of AppProxyProps
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppProxyPropsCopyWith<AppProxyProps> get copyWith => _$AppProxyPropsCopyWithImpl<AppProxyProps>(this as AppProxyProps, _$identity);

  /// Serializes this AppProxyProps to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AppProxyProps;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppProxyProps&&(identical(other.mode, _this.mode) || other.mode == _this.mode)&&(identical(other.globalScope, _this.globalScope) || other.globalScope == _this.globalScope)&&const DeepCollectionEquality().equals(other.profileScopes, _this.profileScopes));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppProxyProps;
  return Object.hash(runtimeType,_this.mode,_this.globalScope,const DeepCollectionEquality().hash(_this.profileScopes));
}

@override
String toString() {
  final _this = this as AppProxyProps;
  return 'AppProxyProps(mode: ${_this.mode}, globalScope: ${_this.globalScope}, profileScopes: ${_this.profileScopes})';
}


}

/// @nodoc
abstract mixin class $AppProxyPropsCopyWith<$Res>  {
  factory $AppProxyPropsCopyWith(AppProxyProps value, $Res Function(AppProxyProps) _then) = _$AppProxyPropsCopyWithImpl;
@useResult
$Res call({
 AppProxyMode mode, AppProxyScope globalScope, Map<String, AppProxyScope> profileScopes
});


$AppProxyScopeCopyWith<$Res> get globalScope;

}
/// @nodoc
class _$AppProxyPropsCopyWithImpl<$Res>
    implements $AppProxyPropsCopyWith<$Res> {
  _$AppProxyPropsCopyWithImpl(this._self, this._then);

  final AppProxyProps _self;
  final $Res Function(AppProxyProps) _then;

/// Create a copy of AppProxyProps
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? mode = null,Object? globalScope = null,Object? profileScopes = null,}) {
  return _then(AppProxyProps(
mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as AppProxyMode,globalScope: null == globalScope ? _self.globalScope : globalScope // ignore: cast_nullable_to_non_nullable
as AppProxyScope,profileScopes: null == profileScopes ? _self.profileScopes : profileScopes // ignore: cast_nullable_to_non_nullable
as Map<String, AppProxyScope>,
  ));
}
/// Create a copy of AppProxyProps
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyScopeCopyWith<$Res> get globalScope {
  
  return $AppProxyScopeCopyWith<$Res>(_self.globalScope, (value) {
    return _then(_self.copyWith(globalScope: value));
  });
}
}


/// Adds pattern-matching-related methods to [AppProxyProps].
extension AppProxyPropsPatterns on AppProxyProps {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppProxyProps value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppProxyProps() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppProxyProps value)  $default,){
final _that = this;
switch (_that) {
case _AppProxyProps():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppProxyProps value)?  $default,){
final _that = this;
switch (_that) {
case _AppProxyProps() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( AppProxyMode mode,  AppProxyScope globalScope,  Map<String, AppProxyScope> profileScopes)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppProxyProps() when $default != null:
return $default(_that.mode,_that.globalScope,_that.profileScopes);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( AppProxyMode mode,  AppProxyScope globalScope,  Map<String, AppProxyScope> profileScopes)  $default,) {final _that = this;
switch (_that) {
case _AppProxyProps():
return $default(_that.mode,_that.globalScope,_that.profileScopes);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( AppProxyMode mode,  AppProxyScope globalScope,  Map<String, AppProxyScope> profileScopes)?  $default,) {final _that = this;
switch (_that) {
case _AppProxyProps() when $default != null:
return $default(_that.mode,_that.globalScope,_that.profileScopes);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AppProxyProps implements AppProxyProps {
  const _AppProxyProps({this.mode = AppProxyMode.off, this.globalScope = const AppProxyScope(),  Map<String, AppProxyScope> profileScopes = const {}}): _profileScopes = profileScopes;
  factory _AppProxyProps.fromJson(Map<String, dynamic> json) => _$AppProxyPropsFromJson(json);

@override@JsonKey() final  AppProxyMode mode;
@override@JsonKey() final  AppProxyScope globalScope;
 final  Map<String, AppProxyScope> _profileScopes;
@override@JsonKey() Map<String, AppProxyScope> get profileScopes {
  if (_profileScopes is EqualUnmodifiableMapView) return _profileScopes;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_profileScopes);
}


/// Create a copy of AppProxyProps
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppProxyPropsCopyWith<_AppProxyProps> get copyWith => __$AppProxyPropsCopyWithImpl<_AppProxyProps>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AppProxyPropsToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppProxyProps&&(identical(other.mode, mode) || other.mode == mode)&&(identical(other.globalScope, globalScope) || other.globalScope == globalScope)&&const DeepCollectionEquality().equals(other.profileScopes, _profileScopes));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,mode,globalScope,const DeepCollectionEquality().hash(_profileScopes));
}

@override
String toString() {
    return 'AppProxyProps(mode: $mode, globalScope: $globalScope, profileScopes: $profileScopes)';
}


}

/// @nodoc
abstract mixin class _$AppProxyPropsCopyWith<$Res> implements $AppProxyPropsCopyWith<$Res> {
  factory _$AppProxyPropsCopyWith(_AppProxyProps value, $Res Function(_AppProxyProps) _then) = __$AppProxyPropsCopyWithImpl;
@override @useResult
$Res call({
 AppProxyMode mode, AppProxyScope globalScope, Map<String, AppProxyScope> profileScopes
});


@override $AppProxyScopeCopyWith<$Res> get globalScope;

}
/// @nodoc
class __$AppProxyPropsCopyWithImpl<$Res>
    implements _$AppProxyPropsCopyWith<$Res> {
  __$AppProxyPropsCopyWithImpl(this._self, this._then);

  final _AppProxyProps _self;
  final $Res Function(_AppProxyProps) _then;

/// Create a copy of AppProxyProps
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? mode = null,Object? globalScope = null,Object? profileScopes = null,}) {
  return _then(_AppProxyProps(
mode: null == mode ? _self.mode : mode // ignore: cast_nullable_to_non_nullable
as AppProxyMode,globalScope: null == globalScope ? _self.globalScope : globalScope // ignore: cast_nullable_to_non_nullable
as AppProxyScope,profileScopes: null == profileScopes ? _self._profileScopes : profileScopes // ignore: cast_nullable_to_non_nullable
as Map<String, AppProxyScope>,
  ));
}

/// Create a copy of AppProxyProps
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AppProxyScopeCopyWith<$Res> get globalScope {
  
  return $AppProxyScopeCopyWith<$Res>(_self.globalScope, (value) {
    return _then(_self.copyWith(globalScope: value));
  });
}
}

// dart format on
