// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'user_profile.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Address {

 String get street; String get city; String get province; String get postalCode; String get country;
/// Create a copy of Address
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AddressCopyWith<Address> get copyWith => _$AddressCopyWithImpl<Address>(this as Address, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Address;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Address&&(identical(other.street, _this.street) || other.street == _this.street)&&(identical(other.city, _this.city) || other.city == _this.city)&&(identical(other.province, _this.province) || other.province == _this.province)&&(identical(other.postalCode, _this.postalCode) || other.postalCode == _this.postalCode)&&(identical(other.country, _this.country) || other.country == _this.country));
}


@override
int get hashCode {
  final _this = this as Address;
  return Object.hash(runtimeType,_this.street,_this.city,_this.province,_this.postalCode,_this.country);
}

@override
String toString() {
  final _this = this as Address;
  return 'Address(street: ${_this.street}, city: ${_this.city}, province: ${_this.province}, postalCode: ${_this.postalCode}, country: ${_this.country})';
}


}

/// @nodoc
abstract mixin class $AddressCopyWith<$Res>  {
  factory $AddressCopyWith(Address value, $Res Function(Address) _then) = _$AddressCopyWithImpl;
@useResult
$Res call({
 String street, String city, String province, String postalCode, String country
});




}
/// @nodoc
class _$AddressCopyWithImpl<$Res>
    implements $AddressCopyWith<$Res> {
  _$AddressCopyWithImpl(this._self, this._then);

  final Address _self;
  final $Res Function(Address) _then;

/// Create a copy of Address
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? street = null,Object? city = null,Object? province = null,Object? postalCode = null,Object? country = null,}) {
  return _then(Address(
street: null == street ? _self.street : street // ignore: cast_nullable_to_non_nullable
as String,city: null == city ? _self.city : city // ignore: cast_nullable_to_non_nullable
as String,province: null == province ? _self.province : province // ignore: cast_nullable_to_non_nullable
as String,postalCode: null == postalCode ? _self.postalCode : postalCode // ignore: cast_nullable_to_non_nullable
as String,country: null == country ? _self.country : country // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [Address].
extension AddressPatterns on Address {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Address value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Address() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Address value)  $default,){
final _that = this;
switch (_that) {
case _Address():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Address value)?  $default,){
final _that = this;
switch (_that) {
case _Address() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String street,  String city,  String province,  String postalCode,  String country)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Address() when $default != null:
return $default(_that.street,_that.city,_that.province,_that.postalCode,_that.country);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String street,  String city,  String province,  String postalCode,  String country)  $default,) {final _that = this;
switch (_that) {
case _Address():
return $default(_that.street,_that.city,_that.province,_that.postalCode,_that.country);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String street,  String city,  String province,  String postalCode,  String country)?  $default,) {final _that = this;
switch (_that) {
case _Address() when $default != null:
return $default(_that.street,_that.city,_that.province,_that.postalCode,_that.country);case _:
  return null;

}
}

}

/// @nodoc


class _Address extends Address {
  const _Address({this.street = '', this.city = '', this.province = '', this.postalCode = '', this.country = ''}): super._();
  

@override@JsonKey() final  String street;
@override@JsonKey() final  String city;
@override@JsonKey() final  String province;
@override@JsonKey() final  String postalCode;
@override@JsonKey() final  String country;

/// Create a copy of Address
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AddressCopyWith<_Address> get copyWith => __$AddressCopyWithImpl<_Address>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Address&&(identical(other.street, street) || other.street == street)&&(identical(other.city, city) || other.city == city)&&(identical(other.province, province) || other.province == province)&&(identical(other.postalCode, postalCode) || other.postalCode == postalCode)&&(identical(other.country, country) || other.country == country));
}


@override
int get hashCode {
    return Object.hash(runtimeType,street,city,province,postalCode,country);
}

@override
String toString() {
    return 'Address(street: $street, city: $city, province: $province, postalCode: $postalCode, country: $country)';
}


}

/// @nodoc
abstract mixin class _$AddressCopyWith<$Res> implements $AddressCopyWith<$Res> {
  factory _$AddressCopyWith(_Address value, $Res Function(_Address) _then) = __$AddressCopyWithImpl;
@override @useResult
$Res call({
 String street, String city, String province, String postalCode, String country
});




}
/// @nodoc
class __$AddressCopyWithImpl<$Res>
    implements _$AddressCopyWith<$Res> {
  __$AddressCopyWithImpl(this._self, this._then);

  final _Address _self;
  final $Res Function(_Address) _then;

/// Create a copy of Address
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? street = null,Object? city = null,Object? province = null,Object? postalCode = null,Object? country = null,}) {
  return _then(_Address(
street: null == street ? _self.street : street // ignore: cast_nullable_to_non_nullable
as String,city: null == city ? _self.city : city // ignore: cast_nullable_to_non_nullable
as String,province: null == province ? _self.province : province // ignore: cast_nullable_to_non_nullable
as String,postalCode: null == postalCode ? _self.postalCode : postalCode // ignore: cast_nullable_to_non_nullable
as String,country: null == country ? _self.country : country // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$DayHours {

 String get open; String get close;
/// Create a copy of DayHours
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DayHoursCopyWith<DayHours> get copyWith => _$DayHoursCopyWithImpl<DayHours>(this as DayHours, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as DayHours;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DayHours&&(identical(other.open, _this.open) || other.open == _this.open)&&(identical(other.close, _this.close) || other.close == _this.close));
}


@override
int get hashCode {
  final _this = this as DayHours;
  return Object.hash(runtimeType,_this.open,_this.close);
}

@override
String toString() {
  final _this = this as DayHours;
  return 'DayHours(open: ${_this.open}, close: ${_this.close})';
}


}

/// @nodoc
abstract mixin class $DayHoursCopyWith<$Res>  {
  factory $DayHoursCopyWith(DayHours value, $Res Function(DayHours) _then) = _$DayHoursCopyWithImpl;
@useResult
$Res call({
 String open, String close
});




}
/// @nodoc
class _$DayHoursCopyWithImpl<$Res>
    implements $DayHoursCopyWith<$Res> {
  _$DayHoursCopyWithImpl(this._self, this._then);

  final DayHours _self;
  final $Res Function(DayHours) _then;

/// Create a copy of DayHours
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? open = null,Object? close = null,}) {
  return _then(DayHours(
open: null == open ? _self.open : open // ignore: cast_nullable_to_non_nullable
as String,close: null == close ? _self.close : close // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [DayHours].
extension DayHoursPatterns on DayHours {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DayHours value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DayHours() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DayHours value)  $default,){
final _that = this;
switch (_that) {
case _DayHours():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DayHours value)?  $default,){
final _that = this;
switch (_that) {
case _DayHours() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String open,  String close)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DayHours() when $default != null:
return $default(_that.open,_that.close);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String open,  String close)  $default,) {final _that = this;
switch (_that) {
case _DayHours():
return $default(_that.open,_that.close);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String open,  String close)?  $default,) {final _that = this;
switch (_that) {
case _DayHours() when $default != null:
return $default(_that.open,_that.close);case _:
  return null;

}
}

}

/// @nodoc


class _DayHours extends DayHours {
  const _DayHours({required this.open, required this.close}): super._();
  

@override final  String open;
@override final  String close;

/// Create a copy of DayHours
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DayHoursCopyWith<_DayHours> get copyWith => __$DayHoursCopyWithImpl<_DayHours>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DayHours&&(identical(other.open, open) || other.open == open)&&(identical(other.close, close) || other.close == close));
}


@override
int get hashCode {
    return Object.hash(runtimeType,open,close);
}

@override
String toString() {
    return 'DayHours(open: $open, close: $close)';
}


}

/// @nodoc
abstract mixin class _$DayHoursCopyWith<$Res> implements $DayHoursCopyWith<$Res> {
  factory _$DayHoursCopyWith(_DayHours value, $Res Function(_DayHours) _then) = __$DayHoursCopyWithImpl;
@override @useResult
$Res call({
 String open, String close
});




}
/// @nodoc
class __$DayHoursCopyWithImpl<$Res>
    implements _$DayHoursCopyWith<$Res> {
  __$DayHoursCopyWithImpl(this._self, this._then);

  final _DayHours _self;
  final $Res Function(_DayHours) _then;

/// Create a copy of DayHours
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? open = null,Object? close = null,}) {
  return _then(_DayHours(
open: null == open ? _self.open : open // ignore: cast_nullable_to_non_nullable
as String,close: null == close ? _self.close : close // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$BusinessInfo {

 String? get name; String? get email; String? get website; String? get industry; Address? get address; String get timezone; Map<String, DayHours>? get workSchedule; bool get autoReplyEnabled; String get autoReplyMessage;
/// Create a copy of BusinessInfo
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BusinessInfoCopyWith<BusinessInfo> get copyWith => _$BusinessInfoCopyWithImpl<BusinessInfo>(this as BusinessInfo, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as BusinessInfo;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BusinessInfo&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.email, _this.email) || other.email == _this.email)&&(identical(other.website, _this.website) || other.website == _this.website)&&(identical(other.industry, _this.industry) || other.industry == _this.industry)&&(identical(other.address, _this.address) || other.address == _this.address)&&(identical(other.timezone, _this.timezone) || other.timezone == _this.timezone)&&const DeepCollectionEquality().equals(other.workSchedule, _this.workSchedule)&&(identical(other.autoReplyEnabled, _this.autoReplyEnabled) || other.autoReplyEnabled == _this.autoReplyEnabled)&&(identical(other.autoReplyMessage, _this.autoReplyMessage) || other.autoReplyMessage == _this.autoReplyMessage));
}


@override
int get hashCode {
  final _this = this as BusinessInfo;
  return Object.hash(runtimeType,_this.name,_this.email,_this.website,_this.industry,_this.address,_this.timezone,const DeepCollectionEquality().hash(_this.workSchedule),_this.autoReplyEnabled,_this.autoReplyMessage);
}

@override
String toString() {
  final _this = this as BusinessInfo;
  return 'BusinessInfo(name: ${_this.name}, email: ${_this.email}, website: ${_this.website}, industry: ${_this.industry}, address: ${_this.address}, timezone: ${_this.timezone}, workSchedule: ${_this.workSchedule}, autoReplyEnabled: ${_this.autoReplyEnabled}, autoReplyMessage: ${_this.autoReplyMessage})';
}


}

/// @nodoc
abstract mixin class $BusinessInfoCopyWith<$Res>  {
  factory $BusinessInfoCopyWith(BusinessInfo value, $Res Function(BusinessInfo) _then) = _$BusinessInfoCopyWithImpl;
@useResult
$Res call({
 String? name, String? email, String? website, String? industry, Address? address, String timezone, Map<String, DayHours>? workSchedule, bool autoReplyEnabled, String autoReplyMessage
});


$AddressCopyWith<$Res>? get address;

}
/// @nodoc
class _$BusinessInfoCopyWithImpl<$Res>
    implements $BusinessInfoCopyWith<$Res> {
  _$BusinessInfoCopyWithImpl(this._self, this._then);

  final BusinessInfo _self;
  final $Res Function(BusinessInfo) _then;

/// Create a copy of BusinessInfo
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = freezed,Object? email = freezed,Object? website = freezed,Object? industry = freezed,Object? address = freezed,Object? timezone = null,Object? workSchedule = freezed,Object? autoReplyEnabled = null,Object? autoReplyMessage = null,}) {
  return _then(BusinessInfo(
name: freezed == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String?,email: freezed == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String?,website: freezed == website ? _self.website : website // ignore: cast_nullable_to_non_nullable
as String?,industry: freezed == industry ? _self.industry : industry // ignore: cast_nullable_to_non_nullable
as String?,address: freezed == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as Address?,timezone: null == timezone ? _self.timezone : timezone // ignore: cast_nullable_to_non_nullable
as String,workSchedule: freezed == workSchedule ? _self.workSchedule : workSchedule // ignore: cast_nullable_to_non_nullable
as Map<String, DayHours>?,autoReplyEnabled: null == autoReplyEnabled ? _self.autoReplyEnabled : autoReplyEnabled // ignore: cast_nullable_to_non_nullable
as bool,autoReplyMessage: null == autoReplyMessage ? _self.autoReplyMessage : autoReplyMessage // ignore: cast_nullable_to_non_nullable
as String,
  ));
}
/// Create a copy of BusinessInfo
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AddressCopyWith<$Res>? get address {
    if (_self.address == null) {
    return null;
  }

  return $AddressCopyWith<$Res>(_self.address!, (value) {
    return _then(_self.copyWith(address: value));
  });
}
}


/// Adds pattern-matching-related methods to [BusinessInfo].
extension BusinessInfoPatterns on BusinessInfo {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _BusinessInfo value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _BusinessInfo() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BusinessInfo value)  $default,){
final _that = this;
switch (_that) {
case _BusinessInfo():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BusinessInfo value)?  $default,){
final _that = this;
switch (_that) {
case _BusinessInfo() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String? name,  String? email,  String? website,  String? industry,  Address? address,  String timezone,  Map<String, DayHours>? workSchedule,  bool autoReplyEnabled,  String autoReplyMessage)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _BusinessInfo() when $default != null:
return $default(_that.name,_that.email,_that.website,_that.industry,_that.address,_that.timezone,_that.workSchedule,_that.autoReplyEnabled,_that.autoReplyMessage);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String? name,  String? email,  String? website,  String? industry,  Address? address,  String timezone,  Map<String, DayHours>? workSchedule,  bool autoReplyEnabled,  String autoReplyMessage)  $default,) {final _that = this;
switch (_that) {
case _BusinessInfo():
return $default(_that.name,_that.email,_that.website,_that.industry,_that.address,_that.timezone,_that.workSchedule,_that.autoReplyEnabled,_that.autoReplyMessage);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String? name,  String? email,  String? website,  String? industry,  Address? address,  String timezone,  Map<String, DayHours>? workSchedule,  bool autoReplyEnabled,  String autoReplyMessage)?  $default,) {final _that = this;
switch (_that) {
case _BusinessInfo() when $default != null:
return $default(_that.name,_that.email,_that.website,_that.industry,_that.address,_that.timezone,_that.workSchedule,_that.autoReplyEnabled,_that.autoReplyMessage);case _:
  return null;

}
}

}

/// @nodoc


class _BusinessInfo extends BusinessInfo {
  const _BusinessInfo({this.name, this.email, this.website, this.industry, this.address, this.timezone = 'Africa/Johannesburg',  Map<String, DayHours>? workSchedule, this.autoReplyEnabled = false, this.autoReplyMessage = ''}): _workSchedule = workSchedule,super._();
  

@override final  String? name;
@override final  String? email;
@override final  String? website;
@override final  String? industry;
@override final  Address? address;
@override@JsonKey() final  String timezone;
 final  Map<String, DayHours>? _workSchedule;
@override Map<String, DayHours>? get workSchedule {
  final value = _workSchedule;
  if (value == null) return null;
  if (_workSchedule is EqualUnmodifiableMapView) return _workSchedule;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

@override@JsonKey() final  bool autoReplyEnabled;
@override@JsonKey() final  String autoReplyMessage;

/// Create a copy of BusinessInfo
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$BusinessInfoCopyWith<_BusinessInfo> get copyWith => __$BusinessInfoCopyWithImpl<_BusinessInfo>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _BusinessInfo&&(identical(other.name, name) || other.name == name)&&(identical(other.email, email) || other.email == email)&&(identical(other.website, website) || other.website == website)&&(identical(other.industry, industry) || other.industry == industry)&&(identical(other.address, address) || other.address == address)&&(identical(other.timezone, timezone) || other.timezone == timezone)&&const DeepCollectionEquality().equals(other.workSchedule, _workSchedule)&&(identical(other.autoReplyEnabled, autoReplyEnabled) || other.autoReplyEnabled == autoReplyEnabled)&&(identical(other.autoReplyMessage, autoReplyMessage) || other.autoReplyMessage == autoReplyMessage));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name,email,website,industry,address,timezone,const DeepCollectionEquality().hash(_workSchedule),autoReplyEnabled,autoReplyMessage);
}

@override
String toString() {
    return 'BusinessInfo(name: $name, email: $email, website: $website, industry: $industry, address: $address, timezone: $timezone, workSchedule: $workSchedule, autoReplyEnabled: $autoReplyEnabled, autoReplyMessage: $autoReplyMessage)';
}


}

/// @nodoc
abstract mixin class _$BusinessInfoCopyWith<$Res> implements $BusinessInfoCopyWith<$Res> {
  factory _$BusinessInfoCopyWith(_BusinessInfo value, $Res Function(_BusinessInfo) _then) = __$BusinessInfoCopyWithImpl;
@override @useResult
$Res call({
 String? name, String? email, String? website, String? industry, Address? address, String timezone, Map<String, DayHours>? workSchedule, bool autoReplyEnabled, String autoReplyMessage
});


@override $AddressCopyWith<$Res>? get address;

}
/// @nodoc
class __$BusinessInfoCopyWithImpl<$Res>
    implements _$BusinessInfoCopyWith<$Res> {
  __$BusinessInfoCopyWithImpl(this._self, this._then);

  final _BusinessInfo _self;
  final $Res Function(_BusinessInfo) _then;

/// Create a copy of BusinessInfo
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? name = freezed,Object? email = freezed,Object? website = freezed,Object? industry = freezed,Object? address = freezed,Object? timezone = null,Object? workSchedule = freezed,Object? autoReplyEnabled = null,Object? autoReplyMessage = null,}) {
  return _then(_BusinessInfo(
name: freezed == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String?,email: freezed == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String?,website: freezed == website ? _self.website : website // ignore: cast_nullable_to_non_nullable
as String?,industry: freezed == industry ? _self.industry : industry // ignore: cast_nullable_to_non_nullable
as String?,address: freezed == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as Address?,timezone: null == timezone ? _self.timezone : timezone // ignore: cast_nullable_to_non_nullable
as String,workSchedule: freezed == workSchedule ? _self._workSchedule : workSchedule // ignore: cast_nullable_to_non_nullable
as Map<String, DayHours>?,autoReplyEnabled: null == autoReplyEnabled ? _self.autoReplyEnabled : autoReplyEnabled // ignore: cast_nullable_to_non_nullable
as bool,autoReplyMessage: null == autoReplyMessage ? _self.autoReplyMessage : autoReplyMessage // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

/// Create a copy of BusinessInfo
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AddressCopyWith<$Res>? get address {
    if (_self.address == null) {
    return null;
  }

  return $AddressCopyWith<$Res>(_self.address!, (value) {
    return _then(_self.copyWith(address: value));
  });
}
}

/// @nodoc
mixin _$PublicPrivacy {

 PrivacyLevel get lastSeen; PrivacyLevel get profilePhoto; PrivacyLevel get about; PrivacyLevel get groups; PrivacyLevel get calls; bool get readReceipts;
/// Create a copy of PublicPrivacy
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PublicPrivacyCopyWith<PublicPrivacy> get copyWith => _$PublicPrivacyCopyWithImpl<PublicPrivacy>(this as PublicPrivacy, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as PublicPrivacy;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PublicPrivacy&&(identical(other.lastSeen, _this.lastSeen) || other.lastSeen == _this.lastSeen)&&(identical(other.profilePhoto, _this.profilePhoto) || other.profilePhoto == _this.profilePhoto)&&(identical(other.about, _this.about) || other.about == _this.about)&&(identical(other.groups, _this.groups) || other.groups == _this.groups)&&(identical(other.calls, _this.calls) || other.calls == _this.calls)&&(identical(other.readReceipts, _this.readReceipts) || other.readReceipts == _this.readReceipts));
}


@override
int get hashCode {
  final _this = this as PublicPrivacy;
  return Object.hash(runtimeType,_this.lastSeen,_this.profilePhoto,_this.about,_this.groups,_this.calls,_this.readReceipts);
}

@override
String toString() {
  final _this = this as PublicPrivacy;
  return 'PublicPrivacy(lastSeen: ${_this.lastSeen}, profilePhoto: ${_this.profilePhoto}, about: ${_this.about}, groups: ${_this.groups}, calls: ${_this.calls}, readReceipts: ${_this.readReceipts})';
}


}

/// @nodoc
abstract mixin class $PublicPrivacyCopyWith<$Res>  {
  factory $PublicPrivacyCopyWith(PublicPrivacy value, $Res Function(PublicPrivacy) _then) = _$PublicPrivacyCopyWithImpl;
@useResult
$Res call({
 PrivacyLevel lastSeen, PrivacyLevel profilePhoto, PrivacyLevel about, PrivacyLevel groups, PrivacyLevel calls, bool readReceipts
});




}
/// @nodoc
class _$PublicPrivacyCopyWithImpl<$Res>
    implements $PublicPrivacyCopyWith<$Res> {
  _$PublicPrivacyCopyWithImpl(this._self, this._then);

  final PublicPrivacy _self;
  final $Res Function(PublicPrivacy) _then;

/// Create a copy of PublicPrivacy
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? lastSeen = null,Object? profilePhoto = null,Object? about = null,Object? groups = null,Object? calls = null,Object? readReceipts = null,}) {
  return _then(PublicPrivacy(
lastSeen: null == lastSeen ? _self.lastSeen : lastSeen // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,profilePhoto: null == profilePhoto ? _self.profilePhoto : profilePhoto // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,about: null == about ? _self.about : about // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,groups: null == groups ? _self.groups : groups // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,calls: null == calls ? _self.calls : calls // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,readReceipts: null == readReceipts ? _self.readReceipts : readReceipts // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [PublicPrivacy].
extension PublicPrivacyPatterns on PublicPrivacy {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PublicPrivacy value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PublicPrivacy() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PublicPrivacy value)  $default,){
final _that = this;
switch (_that) {
case _PublicPrivacy():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PublicPrivacy value)?  $default,){
final _that = this;
switch (_that) {
case _PublicPrivacy() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( PrivacyLevel lastSeen,  PrivacyLevel profilePhoto,  PrivacyLevel about,  PrivacyLevel groups,  PrivacyLevel calls,  bool readReceipts)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PublicPrivacy() when $default != null:
return $default(_that.lastSeen,_that.profilePhoto,_that.about,_that.groups,_that.calls,_that.readReceipts);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( PrivacyLevel lastSeen,  PrivacyLevel profilePhoto,  PrivacyLevel about,  PrivacyLevel groups,  PrivacyLevel calls,  bool readReceipts)  $default,) {final _that = this;
switch (_that) {
case _PublicPrivacy():
return $default(_that.lastSeen,_that.profilePhoto,_that.about,_that.groups,_that.calls,_that.readReceipts);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( PrivacyLevel lastSeen,  PrivacyLevel profilePhoto,  PrivacyLevel about,  PrivacyLevel groups,  PrivacyLevel calls,  bool readReceipts)?  $default,) {final _that = this;
switch (_that) {
case _PublicPrivacy() when $default != null:
return $default(_that.lastSeen,_that.profilePhoto,_that.about,_that.groups,_that.calls,_that.readReceipts);case _:
  return null;

}
}

}

/// @nodoc


class _PublicPrivacy implements PublicPrivacy {
  const _PublicPrivacy({this.lastSeen = PrivacyLevel.contacts, this.profilePhoto = PrivacyLevel.contacts, this.about = PrivacyLevel.everyone, this.groups = PrivacyLevel.contacts, this.calls = PrivacyLevel.everyone, this.readReceipts = true});
  

@override@JsonKey() final  PrivacyLevel lastSeen;
@override@JsonKey() final  PrivacyLevel profilePhoto;
@override@JsonKey() final  PrivacyLevel about;
@override@JsonKey() final  PrivacyLevel groups;
@override@JsonKey() final  PrivacyLevel calls;
@override@JsonKey() final  bool readReceipts;

/// Create a copy of PublicPrivacy
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PublicPrivacyCopyWith<_PublicPrivacy> get copyWith => __$PublicPrivacyCopyWithImpl<_PublicPrivacy>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _PublicPrivacy&&(identical(other.lastSeen, lastSeen) || other.lastSeen == lastSeen)&&(identical(other.profilePhoto, profilePhoto) || other.profilePhoto == profilePhoto)&&(identical(other.about, about) || other.about == about)&&(identical(other.groups, groups) || other.groups == groups)&&(identical(other.calls, calls) || other.calls == calls)&&(identical(other.readReceipts, readReceipts) || other.readReceipts == readReceipts));
}


@override
int get hashCode {
    return Object.hash(runtimeType,lastSeen,profilePhoto,about,groups,calls,readReceipts);
}

@override
String toString() {
    return 'PublicPrivacy(lastSeen: $lastSeen, profilePhoto: $profilePhoto, about: $about, groups: $groups, calls: $calls, readReceipts: $readReceipts)';
}


}

/// @nodoc
abstract mixin class _$PublicPrivacyCopyWith<$Res> implements $PublicPrivacyCopyWith<$Res> {
  factory _$PublicPrivacyCopyWith(_PublicPrivacy value, $Res Function(_PublicPrivacy) _then) = __$PublicPrivacyCopyWithImpl;
@override @useResult
$Res call({
 PrivacyLevel lastSeen, PrivacyLevel profilePhoto, PrivacyLevel about, PrivacyLevel groups, PrivacyLevel calls, bool readReceipts
});




}
/// @nodoc
class __$PublicPrivacyCopyWithImpl<$Res>
    implements _$PublicPrivacyCopyWith<$Res> {
  __$PublicPrivacyCopyWithImpl(this._self, this._then);

  final _PublicPrivacy _self;
  final $Res Function(_PublicPrivacy) _then;

/// Create a copy of PublicPrivacy
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? lastSeen = null,Object? profilePhoto = null,Object? about = null,Object? groups = null,Object? calls = null,Object? readReceipts = null,}) {
  return _then(_PublicPrivacy(
lastSeen: null == lastSeen ? _self.lastSeen : lastSeen // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,profilePhoto: null == profilePhoto ? _self.profilePhoto : profilePhoto // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,about: null == about ? _self.about : about // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,groups: null == groups ? _self.groups : groups // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,calls: null == calls ? _self.calls : calls // ignore: cast_nullable_to_non_nullable
as PrivacyLevel,readReceipts: null == readReceipts ? _self.readReceipts : readReceipts // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc
mixin _$UserProfile {

 String get uid; String? get phoneNumber; String get displayName; String? get firstName; String? get lastName; String? get about; String? get photoPath; String get accountType; BusinessInfo? get business; PublicPrivacy get privacy; bool get identityVerified;/// Verified business tick. Set by ChitChat staff only (never by the account).
 bool get verifiedBusiness;/// Profile effect, header theme and animated photo (personalisation).
 ProfileLook get look; DateTime? get createdAt;
/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UserProfileCopyWith<UserProfile> get copyWith => _$UserProfileCopyWithImpl<UserProfile>(this as UserProfile, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as UserProfile;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UserProfile&&(identical(other.uid, _this.uid) || other.uid == _this.uid)&&(identical(other.phoneNumber, _this.phoneNumber) || other.phoneNumber == _this.phoneNumber)&&(identical(other.displayName, _this.displayName) || other.displayName == _this.displayName)&&(identical(other.firstName, _this.firstName) || other.firstName == _this.firstName)&&(identical(other.lastName, _this.lastName) || other.lastName == _this.lastName)&&(identical(other.about, _this.about) || other.about == _this.about)&&(identical(other.photoPath, _this.photoPath) || other.photoPath == _this.photoPath)&&(identical(other.accountType, _this.accountType) || other.accountType == _this.accountType)&&(identical(other.business, _this.business) || other.business == _this.business)&&(identical(other.privacy, _this.privacy) || other.privacy == _this.privacy)&&(identical(other.identityVerified, _this.identityVerified) || other.identityVerified == _this.identityVerified)&&(identical(other.verifiedBusiness, _this.verifiedBusiness) || other.verifiedBusiness == _this.verifiedBusiness)&&(identical(other.look, _this.look) || other.look == _this.look)&&(identical(other.createdAt, _this.createdAt) || other.createdAt == _this.createdAt));
}


@override
int get hashCode {
  final _this = this as UserProfile;
  return Object.hash(runtimeType,_this.uid,_this.phoneNumber,_this.displayName,_this.firstName,_this.lastName,_this.about,_this.photoPath,_this.accountType,_this.business,_this.privacy,_this.identityVerified,_this.verifiedBusiness,_this.look,_this.createdAt);
}

@override
String toString() {
  final _this = this as UserProfile;
  return 'UserProfile(uid: ${_this.uid}, phoneNumber: ${_this.phoneNumber}, displayName: ${_this.displayName}, firstName: ${_this.firstName}, lastName: ${_this.lastName}, about: ${_this.about}, photoPath: ${_this.photoPath}, accountType: ${_this.accountType}, business: ${_this.business}, privacy: ${_this.privacy}, identityVerified: ${_this.identityVerified}, verifiedBusiness: ${_this.verifiedBusiness}, look: ${_this.look}, createdAt: ${_this.createdAt})';
}


}

/// @nodoc
abstract mixin class $UserProfileCopyWith<$Res>  {
  factory $UserProfileCopyWith(UserProfile value, $Res Function(UserProfile) _then) = _$UserProfileCopyWithImpl;
@useResult
$Res call({
 String uid, String? phoneNumber, String displayName, String? firstName, String? lastName, String? about, String? photoPath, String accountType, BusinessInfo? business, PublicPrivacy privacy, bool identityVerified, bool verifiedBusiness, ProfileLook look, DateTime? createdAt
});


$BusinessInfoCopyWith<$Res>? get business;$PublicPrivacyCopyWith<$Res> get privacy;

}
/// @nodoc
class _$UserProfileCopyWithImpl<$Res>
    implements $UserProfileCopyWith<$Res> {
  _$UserProfileCopyWithImpl(this._self, this._then);

  final UserProfile _self;
  final $Res Function(UserProfile) _then;

/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? uid = null,Object? phoneNumber = freezed,Object? displayName = null,Object? firstName = freezed,Object? lastName = freezed,Object? about = freezed,Object? photoPath = freezed,Object? accountType = null,Object? business = freezed,Object? privacy = null,Object? identityVerified = null,Object? verifiedBusiness = null,Object? look = null,Object? createdAt = freezed,}) {
  return _then(UserProfile(
uid: null == uid ? _self.uid : uid // ignore: cast_nullable_to_non_nullable
as String,phoneNumber: freezed == phoneNumber ? _self.phoneNumber : phoneNumber // ignore: cast_nullable_to_non_nullable
as String?,displayName: null == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String,firstName: freezed == firstName ? _self.firstName : firstName // ignore: cast_nullable_to_non_nullable
as String?,lastName: freezed == lastName ? _self.lastName : lastName // ignore: cast_nullable_to_non_nullable
as String?,about: freezed == about ? _self.about : about // ignore: cast_nullable_to_non_nullable
as String?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,accountType: null == accountType ? _self.accountType : accountType // ignore: cast_nullable_to_non_nullable
as String,business: freezed == business ? _self.business : business // ignore: cast_nullable_to_non_nullable
as BusinessInfo?,privacy: null == privacy ? _self.privacy : privacy // ignore: cast_nullable_to_non_nullable
as PublicPrivacy,identityVerified: null == identityVerified ? _self.identityVerified : identityVerified // ignore: cast_nullable_to_non_nullable
as bool,verifiedBusiness: null == verifiedBusiness ? _self.verifiedBusiness : verifiedBusiness // ignore: cast_nullable_to_non_nullable
as bool,look: null == look ? _self.look : look // ignore: cast_nullable_to_non_nullable
as ProfileLook,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}
/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$BusinessInfoCopyWith<$Res>? get business {
    if (_self.business == null) {
    return null;
  }

  return $BusinessInfoCopyWith<$Res>(_self.business!, (value) {
    return _then(_self.copyWith(business: value));
  });
}/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PublicPrivacyCopyWith<$Res> get privacy {
  
  return $PublicPrivacyCopyWith<$Res>(_self.privacy, (value) {
    return _then(_self.copyWith(privacy: value));
  });
}
}


/// Adds pattern-matching-related methods to [UserProfile].
extension UserProfilePatterns on UserProfile {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _UserProfile value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _UserProfile() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _UserProfile value)  $default,){
final _that = this;
switch (_that) {
case _UserProfile():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _UserProfile value)?  $default,){
final _that = this;
switch (_that) {
case _UserProfile() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String uid,  String? phoneNumber,  String displayName,  String? firstName,  String? lastName,  String? about,  String? photoPath,  String accountType,  BusinessInfo? business,  PublicPrivacy privacy,  bool identityVerified,  bool verifiedBusiness,  ProfileLook look,  DateTime? createdAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _UserProfile() when $default != null:
return $default(_that.uid,_that.phoneNumber,_that.displayName,_that.firstName,_that.lastName,_that.about,_that.photoPath,_that.accountType,_that.business,_that.privacy,_that.identityVerified,_that.verifiedBusiness,_that.look,_that.createdAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String uid,  String? phoneNumber,  String displayName,  String? firstName,  String? lastName,  String? about,  String? photoPath,  String accountType,  BusinessInfo? business,  PublicPrivacy privacy,  bool identityVerified,  bool verifiedBusiness,  ProfileLook look,  DateTime? createdAt)  $default,) {final _that = this;
switch (_that) {
case _UserProfile():
return $default(_that.uid,_that.phoneNumber,_that.displayName,_that.firstName,_that.lastName,_that.about,_that.photoPath,_that.accountType,_that.business,_that.privacy,_that.identityVerified,_that.verifiedBusiness,_that.look,_that.createdAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String uid,  String? phoneNumber,  String displayName,  String? firstName,  String? lastName,  String? about,  String? photoPath,  String accountType,  BusinessInfo? business,  PublicPrivacy privacy,  bool identityVerified,  bool verifiedBusiness,  ProfileLook look,  DateTime? createdAt)?  $default,) {final _that = this;
switch (_that) {
case _UserProfile() when $default != null:
return $default(_that.uid,_that.phoneNumber,_that.displayName,_that.firstName,_that.lastName,_that.about,_that.photoPath,_that.accountType,_that.business,_that.privacy,_that.identityVerified,_that.verifiedBusiness,_that.look,_that.createdAt);case _:
  return null;

}
}

}

/// @nodoc


class _UserProfile extends UserProfile {
  const _UserProfile({required this.uid, this.phoneNumber, this.displayName = '', this.firstName, this.lastName, this.about, this.photoPath, this.accountType = 'personal', this.business, this.privacy = const PublicPrivacy(), this.identityVerified = true, this.verifiedBusiness = false, this.look = ProfileLook.none, this.createdAt}): super._();
  

@override final  String uid;
@override final  String? phoneNumber;
@override@JsonKey() final  String displayName;
@override final  String? firstName;
@override final  String? lastName;
@override final  String? about;
@override final  String? photoPath;
@override@JsonKey() final  String accountType;
@override final  BusinessInfo? business;
@override@JsonKey() final  PublicPrivacy privacy;
@override@JsonKey() final  bool identityVerified;
/// Verified business tick. Set by ChitChat staff only (never by the account).
@override@JsonKey() final  bool verifiedBusiness;
/// Profile effect, header theme and animated photo (personalisation).
@override@JsonKey() final  ProfileLook look;
@override final  DateTime? createdAt;

/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$UserProfileCopyWith<_UserProfile> get copyWith => __$UserProfileCopyWithImpl<_UserProfile>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _UserProfile&&(identical(other.uid, uid) || other.uid == uid)&&(identical(other.phoneNumber, phoneNumber) || other.phoneNumber == phoneNumber)&&(identical(other.displayName, displayName) || other.displayName == displayName)&&(identical(other.firstName, firstName) || other.firstName == firstName)&&(identical(other.lastName, lastName) || other.lastName == lastName)&&(identical(other.about, about) || other.about == about)&&(identical(other.photoPath, photoPath) || other.photoPath == photoPath)&&(identical(other.accountType, accountType) || other.accountType == accountType)&&(identical(other.business, business) || other.business == business)&&(identical(other.privacy, privacy) || other.privacy == privacy)&&(identical(other.identityVerified, identityVerified) || other.identityVerified == identityVerified)&&(identical(other.verifiedBusiness, verifiedBusiness) || other.verifiedBusiness == verifiedBusiness)&&(identical(other.look, look) || other.look == look)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt));
}


@override
int get hashCode {
    return Object.hash(runtimeType,uid,phoneNumber,displayName,firstName,lastName,about,photoPath,accountType,business,privacy,identityVerified,verifiedBusiness,look,createdAt);
}

@override
String toString() {
    return 'UserProfile(uid: $uid, phoneNumber: $phoneNumber, displayName: $displayName, firstName: $firstName, lastName: $lastName, about: $about, photoPath: $photoPath, accountType: $accountType, business: $business, privacy: $privacy, identityVerified: $identityVerified, verifiedBusiness: $verifiedBusiness, look: $look, createdAt: $createdAt)';
}


}

/// @nodoc
abstract mixin class _$UserProfileCopyWith<$Res> implements $UserProfileCopyWith<$Res> {
  factory _$UserProfileCopyWith(_UserProfile value, $Res Function(_UserProfile) _then) = __$UserProfileCopyWithImpl;
@override @useResult
$Res call({
 String uid, String? phoneNumber, String displayName, String? firstName, String? lastName, String? about, String? photoPath, String accountType, BusinessInfo? business, PublicPrivacy privacy, bool identityVerified, bool verifiedBusiness, ProfileLook look, DateTime? createdAt
});


@override $BusinessInfoCopyWith<$Res>? get business;@override $PublicPrivacyCopyWith<$Res> get privacy;

}
/// @nodoc
class __$UserProfileCopyWithImpl<$Res>
    implements _$UserProfileCopyWith<$Res> {
  __$UserProfileCopyWithImpl(this._self, this._then);

  final _UserProfile _self;
  final $Res Function(_UserProfile) _then;

/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? uid = null,Object? phoneNumber = freezed,Object? displayName = null,Object? firstName = freezed,Object? lastName = freezed,Object? about = freezed,Object? photoPath = freezed,Object? accountType = null,Object? business = freezed,Object? privacy = null,Object? identityVerified = null,Object? verifiedBusiness = null,Object? look = null,Object? createdAt = freezed,}) {
  return _then(_UserProfile(
uid: null == uid ? _self.uid : uid // ignore: cast_nullable_to_non_nullable
as String,phoneNumber: freezed == phoneNumber ? _self.phoneNumber : phoneNumber // ignore: cast_nullable_to_non_nullable
as String?,displayName: null == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String,firstName: freezed == firstName ? _self.firstName : firstName // ignore: cast_nullable_to_non_nullable
as String?,lastName: freezed == lastName ? _self.lastName : lastName // ignore: cast_nullable_to_non_nullable
as String?,about: freezed == about ? _self.about : about // ignore: cast_nullable_to_non_nullable
as String?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,accountType: null == accountType ? _self.accountType : accountType // ignore: cast_nullable_to_non_nullable
as String,business: freezed == business ? _self.business : business // ignore: cast_nullable_to_non_nullable
as BusinessInfo?,privacy: null == privacy ? _self.privacy : privacy // ignore: cast_nullable_to_non_nullable
as PublicPrivacy,identityVerified: null == identityVerified ? _self.identityVerified : identityVerified // ignore: cast_nullable_to_non_nullable
as bool,verifiedBusiness: null == verifiedBusiness ? _self.verifiedBusiness : verifiedBusiness // ignore: cast_nullable_to_non_nullable
as bool,look: null == look ? _self.look : look // ignore: cast_nullable_to_non_nullable
as ProfileLook,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$BusinessInfoCopyWith<$Res>? get business {
    if (_self.business == null) {
    return null;
  }

  return $BusinessInfoCopyWith<$Res>(_self.business!, (value) {
    return _then(_self.copyWith(business: value));
  });
}/// Create a copy of UserProfile
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PublicPrivacyCopyWith<$Res> get privacy {
  
  return $PublicPrivacyCopyWith<$Res>(_self.privacy, (value) {
    return _then(_self.copyWith(privacy: value));
  });
}
}

// dart format on
