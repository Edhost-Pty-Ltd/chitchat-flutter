// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'chat_models.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$LastMessage {

 String get id; String get text; String get type; String get senderId; DateTime? get at;/// A reply to a status (the chat list shows the status icon first).
 bool get statusReply;
/// Create a copy of LastMessage
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LastMessageCopyWith<LastMessage> get copyWith => _$LastMessageCopyWithImpl<LastMessage>(this as LastMessage, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as LastMessage;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LastMessage&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.type, _this.type) || other.type == _this.type)&&(identical(other.senderId, _this.senderId) || other.senderId == _this.senderId)&&(identical(other.at, _this.at) || other.at == _this.at)&&(identical(other.statusReply, _this.statusReply) || other.statusReply == _this.statusReply));
}


@override
int get hashCode {
  final _this = this as LastMessage;
  return Object.hash(runtimeType,_this.id,_this.text,_this.type,_this.senderId,_this.at,_this.statusReply);
}

@override
String toString() {
  final _this = this as LastMessage;
  return 'LastMessage(id: ${_this.id}, text: ${_this.text}, type: ${_this.type}, senderId: ${_this.senderId}, at: ${_this.at}, statusReply: ${_this.statusReply})';
}


}

/// @nodoc
abstract mixin class $LastMessageCopyWith<$Res>  {
  factory $LastMessageCopyWith(LastMessage value, $Res Function(LastMessage) _then) = _$LastMessageCopyWithImpl;
@useResult
$Res call({
 String id, String text, String type, String senderId, DateTime? at, bool statusReply
});




}
/// @nodoc
class _$LastMessageCopyWithImpl<$Res>
    implements $LastMessageCopyWith<$Res> {
  _$LastMessageCopyWithImpl(this._self, this._then);

  final LastMessage _self;
  final $Res Function(LastMessage) _then;

/// Create a copy of LastMessage
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? text = null,Object? type = null,Object? senderId = null,Object? at = freezed,Object? statusReply = null,}) {
  return _then(LastMessage(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as String,senderId: null == senderId ? _self.senderId : senderId // ignore: cast_nullable_to_non_nullable
as String,at: freezed == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime?,statusReply: null == statusReply ? _self.statusReply : statusReply // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [LastMessage].
extension LastMessagePatterns on LastMessage {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _LastMessage value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _LastMessage() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _LastMessage value)  $default,){
final _that = this;
switch (_that) {
case _LastMessage():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _LastMessage value)?  $default,){
final _that = this;
switch (_that) {
case _LastMessage() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String text,  String type,  String senderId,  DateTime? at,  bool statusReply)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _LastMessage() when $default != null:
return $default(_that.id,_that.text,_that.type,_that.senderId,_that.at,_that.statusReply);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String text,  String type,  String senderId,  DateTime? at,  bool statusReply)  $default,) {final _that = this;
switch (_that) {
case _LastMessage():
return $default(_that.id,_that.text,_that.type,_that.senderId,_that.at,_that.statusReply);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String text,  String type,  String senderId,  DateTime? at,  bool statusReply)?  $default,) {final _that = this;
switch (_that) {
case _LastMessage() when $default != null:
return $default(_that.id,_that.text,_that.type,_that.senderId,_that.at,_that.statusReply);case _:
  return null;

}
}

}

/// @nodoc


class _LastMessage implements LastMessage {
  const _LastMessage({required this.id, required this.text, required this.type, required this.senderId, this.at, this.statusReply = false});
  

@override final  String id;
@override final  String text;
@override final  String type;
@override final  String senderId;
@override final  DateTime? at;
/// A reply to a status (the chat list shows the status icon first).
@override@JsonKey() final  bool statusReply;

/// Create a copy of LastMessage
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$LastMessageCopyWith<_LastMessage> get copyWith => __$LastMessageCopyWithImpl<_LastMessage>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _LastMessage&&(identical(other.id, id) || other.id == id)&&(identical(other.text, text) || other.text == text)&&(identical(other.type, type) || other.type == type)&&(identical(other.senderId, senderId) || other.senderId == senderId)&&(identical(other.at, at) || other.at == at)&&(identical(other.statusReply, statusReply) || other.statusReply == statusReply));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,text,type,senderId,at,statusReply);
}

@override
String toString() {
    return 'LastMessage(id: $id, text: $text, type: $type, senderId: $senderId, at: $at, statusReply: $statusReply)';
}


}

/// @nodoc
abstract mixin class _$LastMessageCopyWith<$Res> implements $LastMessageCopyWith<$Res> {
  factory _$LastMessageCopyWith(_LastMessage value, $Res Function(_LastMessage) _then) = __$LastMessageCopyWithImpl;
@override @useResult
$Res call({
 String id, String text, String type, String senderId, DateTime? at, bool statusReply
});




}
/// @nodoc
class __$LastMessageCopyWithImpl<$Res>
    implements _$LastMessageCopyWith<$Res> {
  __$LastMessageCopyWithImpl(this._self, this._then);

  final _LastMessage _self;
  final $Res Function(_LastMessage) _then;

/// Create a copy of LastMessage
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? text = null,Object? type = null,Object? senderId = null,Object? at = freezed,Object? statusReply = null,}) {
  return _then(_LastMessage(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as String,senderId: null == senderId ? _self.senderId : senderId // ignore: cast_nullable_to_non_nullable
as String,at: freezed == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime?,statusReply: null == statusReply ? _self.statusReply : statusReply // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc
mixin _$InboxEntry {

 String get chatId; ChatType get type; String? get otherUid; String? get title; String? get photoPath; LastMessage? get lastMessage; LastReaction? get lastReaction; int get unreadCount; bool get pinned; bool get archived; bool get hidden; bool get removed; DateTime? get mutedUntil; DateTime? get clearedAt; DateTime? get updatedAt; List<String> get labelIds;/// Read with read receipts off: messages up to here were read privately
/// and never get a receipt, even if receipts are turned on again.
 DateTime? get privateReadAt;/// Receipts of my latest message, on my own row (functions
/// onMessageUpdated): which message, and delivered | read. Applies only
/// while it is still the last message. See message_status.dart.
 String? get lastStatusId; String? get lastStatus;/// Someone @mentioned me in this group since I last read it (functions
/// onMessageCreated; cleared when I read the chat).
 bool get mentioned;
/// Create a copy of InboxEntry
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InboxEntryCopyWith<InboxEntry> get copyWith => _$InboxEntryCopyWithImpl<InboxEntry>(this as InboxEntry, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as InboxEntry;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is InboxEntry&&(identical(other.chatId, _this.chatId) || other.chatId == _this.chatId)&&(identical(other.type, _this.type) || other.type == _this.type)&&(identical(other.otherUid, _this.otherUid) || other.otherUid == _this.otherUid)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.photoPath, _this.photoPath) || other.photoPath == _this.photoPath)&&(identical(other.lastMessage, _this.lastMessage) || other.lastMessage == _this.lastMessage)&&(identical(other.lastReaction, _this.lastReaction) || other.lastReaction == _this.lastReaction)&&(identical(other.unreadCount, _this.unreadCount) || other.unreadCount == _this.unreadCount)&&(identical(other.pinned, _this.pinned) || other.pinned == _this.pinned)&&(identical(other.archived, _this.archived) || other.archived == _this.archived)&&(identical(other.hidden, _this.hidden) || other.hidden == _this.hidden)&&(identical(other.removed, _this.removed) || other.removed == _this.removed)&&(identical(other.mutedUntil, _this.mutedUntil) || other.mutedUntil == _this.mutedUntil)&&(identical(other.clearedAt, _this.clearedAt) || other.clearedAt == _this.clearedAt)&&(identical(other.updatedAt, _this.updatedAt) || other.updatedAt == _this.updatedAt)&&const DeepCollectionEquality().equals(other.labelIds, _this.labelIds)&&(identical(other.privateReadAt, _this.privateReadAt) || other.privateReadAt == _this.privateReadAt)&&(identical(other.lastStatusId, _this.lastStatusId) || other.lastStatusId == _this.lastStatusId)&&(identical(other.lastStatus, _this.lastStatus) || other.lastStatus == _this.lastStatus)&&(identical(other.mentioned, _this.mentioned) || other.mentioned == _this.mentioned));
}


@override
int get hashCode {
  final _this = this as InboxEntry;
  return Object.hashAll([runtimeType,_this.chatId,_this.type,_this.otherUid,_this.title,_this.photoPath,_this.lastMessage,_this.lastReaction,_this.unreadCount,_this.pinned,_this.archived,_this.hidden,_this.removed,_this.mutedUntil,_this.clearedAt,_this.updatedAt,const DeepCollectionEquality().hash(_this.labelIds),_this.privateReadAt,_this.lastStatusId,_this.lastStatus,_this.mentioned]);
}

@override
String toString() {
  final _this = this as InboxEntry;
  return 'InboxEntry(chatId: ${_this.chatId}, type: ${_this.type}, otherUid: ${_this.otherUid}, title: ${_this.title}, photoPath: ${_this.photoPath}, lastMessage: ${_this.lastMessage}, lastReaction: ${_this.lastReaction}, unreadCount: ${_this.unreadCount}, pinned: ${_this.pinned}, archived: ${_this.archived}, hidden: ${_this.hidden}, removed: ${_this.removed}, mutedUntil: ${_this.mutedUntil}, clearedAt: ${_this.clearedAt}, updatedAt: ${_this.updatedAt}, labelIds: ${_this.labelIds}, privateReadAt: ${_this.privateReadAt}, lastStatusId: ${_this.lastStatusId}, lastStatus: ${_this.lastStatus}, mentioned: ${_this.mentioned})';
}


}

/// @nodoc
abstract mixin class $InboxEntryCopyWith<$Res>  {
  factory $InboxEntryCopyWith(InboxEntry value, $Res Function(InboxEntry) _then) = _$InboxEntryCopyWithImpl;
@useResult
$Res call({
 String chatId, ChatType type, String? otherUid, String? title, String? photoPath, LastMessage? lastMessage, LastReaction? lastReaction, int unreadCount, bool pinned, bool archived, bool hidden, bool removed, DateTime? mutedUntil, DateTime? clearedAt, DateTime? updatedAt, List<String> labelIds, DateTime? privateReadAt, String? lastStatusId, String? lastStatus, bool mentioned
});


$LastMessageCopyWith<$Res>? get lastMessage;

}
/// @nodoc
class _$InboxEntryCopyWithImpl<$Res>
    implements $InboxEntryCopyWith<$Res> {
  _$InboxEntryCopyWithImpl(this._self, this._then);

  final InboxEntry _self;
  final $Res Function(InboxEntry) _then;

/// Create a copy of InboxEntry
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? chatId = null,Object? type = null,Object? otherUid = freezed,Object? title = freezed,Object? photoPath = freezed,Object? lastMessage = freezed,Object? lastReaction = freezed,Object? unreadCount = null,Object? pinned = null,Object? archived = null,Object? hidden = null,Object? removed = null,Object? mutedUntil = freezed,Object? clearedAt = freezed,Object? updatedAt = freezed,Object? labelIds = null,Object? privateReadAt = freezed,Object? lastStatusId = freezed,Object? lastStatus = freezed,Object? mentioned = null,}) {
  return _then(InboxEntry(
chatId: null == chatId ? _self.chatId : chatId // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as ChatType,otherUid: freezed == otherUid ? _self.otherUid : otherUid // ignore: cast_nullable_to_non_nullable
as String?,title: freezed == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,lastMessage: freezed == lastMessage ? _self.lastMessage : lastMessage // ignore: cast_nullable_to_non_nullable
as LastMessage?,lastReaction: freezed == lastReaction ? _self.lastReaction : lastReaction // ignore: cast_nullable_to_non_nullable
as LastReaction?,unreadCount: null == unreadCount ? _self.unreadCount : unreadCount // ignore: cast_nullable_to_non_nullable
as int,pinned: null == pinned ? _self.pinned : pinned // ignore: cast_nullable_to_non_nullable
as bool,archived: null == archived ? _self.archived : archived // ignore: cast_nullable_to_non_nullable
as bool,hidden: null == hidden ? _self.hidden : hidden // ignore: cast_nullable_to_non_nullable
as bool,removed: null == removed ? _self.removed : removed // ignore: cast_nullable_to_non_nullable
as bool,mutedUntil: freezed == mutedUntil ? _self.mutedUntil : mutedUntil // ignore: cast_nullable_to_non_nullable
as DateTime?,clearedAt: freezed == clearedAt ? _self.clearedAt : clearedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,updatedAt: freezed == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,labelIds: null == labelIds ? _self.labelIds : labelIds // ignore: cast_nullable_to_non_nullable
as List<String>,privateReadAt: freezed == privateReadAt ? _self.privateReadAt : privateReadAt // ignore: cast_nullable_to_non_nullable
as DateTime?,lastStatusId: freezed == lastStatusId ? _self.lastStatusId : lastStatusId // ignore: cast_nullable_to_non_nullable
as String?,lastStatus: freezed == lastStatus ? _self.lastStatus : lastStatus // ignore: cast_nullable_to_non_nullable
as String?,mentioned: null == mentioned ? _self.mentioned : mentioned // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of InboxEntry
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$LastMessageCopyWith<$Res>? get lastMessage {
    if (_self.lastMessage == null) {
    return null;
  }

  return $LastMessageCopyWith<$Res>(_self.lastMessage!, (value) {
    return _then(_self.copyWith(lastMessage: value));
  });
}
}


/// Adds pattern-matching-related methods to [InboxEntry].
extension InboxEntryPatterns on InboxEntry {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _InboxEntry value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _InboxEntry() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _InboxEntry value)  $default,){
final _that = this;
switch (_that) {
case _InboxEntry():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _InboxEntry value)?  $default,){
final _that = this;
switch (_that) {
case _InboxEntry() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String chatId,  ChatType type,  String? otherUid,  String? title,  String? photoPath,  LastMessage? lastMessage,  LastReaction? lastReaction,  int unreadCount,  bool pinned,  bool archived,  bool hidden,  bool removed,  DateTime? mutedUntil,  DateTime? clearedAt,  DateTime? updatedAt,  List<String> labelIds,  DateTime? privateReadAt,  String? lastStatusId,  String? lastStatus,  bool mentioned)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _InboxEntry() when $default != null:
return $default(_that.chatId,_that.type,_that.otherUid,_that.title,_that.photoPath,_that.lastMessage,_that.lastReaction,_that.unreadCount,_that.pinned,_that.archived,_that.hidden,_that.removed,_that.mutedUntil,_that.clearedAt,_that.updatedAt,_that.labelIds,_that.privateReadAt,_that.lastStatusId,_that.lastStatus,_that.mentioned);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String chatId,  ChatType type,  String? otherUid,  String? title,  String? photoPath,  LastMessage? lastMessage,  LastReaction? lastReaction,  int unreadCount,  bool pinned,  bool archived,  bool hidden,  bool removed,  DateTime? mutedUntil,  DateTime? clearedAt,  DateTime? updatedAt,  List<String> labelIds,  DateTime? privateReadAt,  String? lastStatusId,  String? lastStatus,  bool mentioned)  $default,) {final _that = this;
switch (_that) {
case _InboxEntry():
return $default(_that.chatId,_that.type,_that.otherUid,_that.title,_that.photoPath,_that.lastMessage,_that.lastReaction,_that.unreadCount,_that.pinned,_that.archived,_that.hidden,_that.removed,_that.mutedUntil,_that.clearedAt,_that.updatedAt,_that.labelIds,_that.privateReadAt,_that.lastStatusId,_that.lastStatus,_that.mentioned);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String chatId,  ChatType type,  String? otherUid,  String? title,  String? photoPath,  LastMessage? lastMessage,  LastReaction? lastReaction,  int unreadCount,  bool pinned,  bool archived,  bool hidden,  bool removed,  DateTime? mutedUntil,  DateTime? clearedAt,  DateTime? updatedAt,  List<String> labelIds,  DateTime? privateReadAt,  String? lastStatusId,  String? lastStatus,  bool mentioned)?  $default,) {final _that = this;
switch (_that) {
case _InboxEntry() when $default != null:
return $default(_that.chatId,_that.type,_that.otherUid,_that.title,_that.photoPath,_that.lastMessage,_that.lastReaction,_that.unreadCount,_that.pinned,_that.archived,_that.hidden,_that.removed,_that.mutedUntil,_that.clearedAt,_that.updatedAt,_that.labelIds,_that.privateReadAt,_that.lastStatusId,_that.lastStatus,_that.mentioned);case _:
  return null;

}
}

}

/// @nodoc


class _InboxEntry extends InboxEntry {
  const _InboxEntry({required this.chatId, required this.type, this.otherUid, this.title, this.photoPath, this.lastMessage, this.lastReaction, this.unreadCount = 0, this.pinned = false, this.archived = false, this.hidden = false, this.removed = false, this.mutedUntil, this.clearedAt, this.updatedAt,  List<String> labelIds = const <String>[], this.privateReadAt, this.lastStatusId, this.lastStatus, this.mentioned = false}): _labelIds = labelIds,super._();
  

@override final  String chatId;
@override final  ChatType type;
@override final  String? otherUid;
@override final  String? title;
@override final  String? photoPath;
@override final  LastMessage? lastMessage;
@override final  LastReaction? lastReaction;
@override@JsonKey() final  int unreadCount;
@override@JsonKey() final  bool pinned;
@override@JsonKey() final  bool archived;
@override@JsonKey() final  bool hidden;
@override@JsonKey() final  bool removed;
@override final  DateTime? mutedUntil;
@override final  DateTime? clearedAt;
@override final  DateTime? updatedAt;
 final  List<String> _labelIds;
@override@JsonKey() List<String> get labelIds {
  if (_labelIds is EqualUnmodifiableListView) return _labelIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_labelIds);
}

/// Read with read receipts off: messages up to here were read privately
/// and never get a receipt, even if receipts are turned on again.
@override final  DateTime? privateReadAt;
/// Receipts of my latest message, on my own row (functions
/// onMessageUpdated): which message, and delivered | read. Applies only
/// while it is still the last message. See message_status.dart.
@override final  String? lastStatusId;
@override final  String? lastStatus;
/// Someone @mentioned me in this group since I last read it (functions
/// onMessageCreated; cleared when I read the chat).
@override@JsonKey() final  bool mentioned;

/// Create a copy of InboxEntry
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$InboxEntryCopyWith<_InboxEntry> get copyWith => __$InboxEntryCopyWithImpl<_InboxEntry>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _InboxEntry&&(identical(other.chatId, chatId) || other.chatId == chatId)&&(identical(other.type, type) || other.type == type)&&(identical(other.otherUid, otherUid) || other.otherUid == otherUid)&&(identical(other.title, title) || other.title == title)&&(identical(other.photoPath, photoPath) || other.photoPath == photoPath)&&(identical(other.lastMessage, lastMessage) || other.lastMessage == lastMessage)&&(identical(other.lastReaction, lastReaction) || other.lastReaction == lastReaction)&&(identical(other.unreadCount, unreadCount) || other.unreadCount == unreadCount)&&(identical(other.pinned, pinned) || other.pinned == pinned)&&(identical(other.archived, archived) || other.archived == archived)&&(identical(other.hidden, hidden) || other.hidden == hidden)&&(identical(other.removed, removed) || other.removed == removed)&&(identical(other.mutedUntil, mutedUntil) || other.mutedUntil == mutedUntil)&&(identical(other.clearedAt, clearedAt) || other.clearedAt == clearedAt)&&(identical(other.updatedAt, updatedAt) || other.updatedAt == updatedAt)&&const DeepCollectionEquality().equals(other.labelIds, _labelIds)&&(identical(other.privateReadAt, privateReadAt) || other.privateReadAt == privateReadAt)&&(identical(other.lastStatusId, lastStatusId) || other.lastStatusId == lastStatusId)&&(identical(other.lastStatus, lastStatus) || other.lastStatus == lastStatus)&&(identical(other.mentioned, mentioned) || other.mentioned == mentioned));
}


@override
int get hashCode {
    return Object.hashAll([runtimeType,chatId,type,otherUid,title,photoPath,lastMessage,lastReaction,unreadCount,pinned,archived,hidden,removed,mutedUntil,clearedAt,updatedAt,const DeepCollectionEquality().hash(_labelIds),privateReadAt,lastStatusId,lastStatus,mentioned]);
}

@override
String toString() {
    return 'InboxEntry(chatId: $chatId, type: $type, otherUid: $otherUid, title: $title, photoPath: $photoPath, lastMessage: $lastMessage, lastReaction: $lastReaction, unreadCount: $unreadCount, pinned: $pinned, archived: $archived, hidden: $hidden, removed: $removed, mutedUntil: $mutedUntil, clearedAt: $clearedAt, updatedAt: $updatedAt, labelIds: $labelIds, privateReadAt: $privateReadAt, lastStatusId: $lastStatusId, lastStatus: $lastStatus, mentioned: $mentioned)';
}


}

/// @nodoc
abstract mixin class _$InboxEntryCopyWith<$Res> implements $InboxEntryCopyWith<$Res> {
  factory _$InboxEntryCopyWith(_InboxEntry value, $Res Function(_InboxEntry) _then) = __$InboxEntryCopyWithImpl;
@override @useResult
$Res call({
 String chatId, ChatType type, String? otherUid, String? title, String? photoPath, LastMessage? lastMessage, LastReaction? lastReaction, int unreadCount, bool pinned, bool archived, bool hidden, bool removed, DateTime? mutedUntil, DateTime? clearedAt, DateTime? updatedAt, List<String> labelIds, DateTime? privateReadAt, String? lastStatusId, String? lastStatus, bool mentioned
});


@override $LastMessageCopyWith<$Res>? get lastMessage;

}
/// @nodoc
class __$InboxEntryCopyWithImpl<$Res>
    implements _$InboxEntryCopyWith<$Res> {
  __$InboxEntryCopyWithImpl(this._self, this._then);

  final _InboxEntry _self;
  final $Res Function(_InboxEntry) _then;

/// Create a copy of InboxEntry
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? chatId = null,Object? type = null,Object? otherUid = freezed,Object? title = freezed,Object? photoPath = freezed,Object? lastMessage = freezed,Object? lastReaction = freezed,Object? unreadCount = null,Object? pinned = null,Object? archived = null,Object? hidden = null,Object? removed = null,Object? mutedUntil = freezed,Object? clearedAt = freezed,Object? updatedAt = freezed,Object? labelIds = null,Object? privateReadAt = freezed,Object? lastStatusId = freezed,Object? lastStatus = freezed,Object? mentioned = null,}) {
  return _then(_InboxEntry(
chatId: null == chatId ? _self.chatId : chatId // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as ChatType,otherUid: freezed == otherUid ? _self.otherUid : otherUid // ignore: cast_nullable_to_non_nullable
as String?,title: freezed == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,lastMessage: freezed == lastMessage ? _self.lastMessage : lastMessage // ignore: cast_nullable_to_non_nullable
as LastMessage?,lastReaction: freezed == lastReaction ? _self.lastReaction : lastReaction // ignore: cast_nullable_to_non_nullable
as LastReaction?,unreadCount: null == unreadCount ? _self.unreadCount : unreadCount // ignore: cast_nullable_to_non_nullable
as int,pinned: null == pinned ? _self.pinned : pinned // ignore: cast_nullable_to_non_nullable
as bool,archived: null == archived ? _self.archived : archived // ignore: cast_nullable_to_non_nullable
as bool,hidden: null == hidden ? _self.hidden : hidden // ignore: cast_nullable_to_non_nullable
as bool,removed: null == removed ? _self.removed : removed // ignore: cast_nullable_to_non_nullable
as bool,mutedUntil: freezed == mutedUntil ? _self.mutedUntil : mutedUntil // ignore: cast_nullable_to_non_nullable
as DateTime?,clearedAt: freezed == clearedAt ? _self.clearedAt : clearedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,updatedAt: freezed == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,labelIds: null == labelIds ? _self._labelIds : labelIds // ignore: cast_nullable_to_non_nullable
as List<String>,privateReadAt: freezed == privateReadAt ? _self.privateReadAt : privateReadAt // ignore: cast_nullable_to_non_nullable
as DateTime?,lastStatusId: freezed == lastStatusId ? _self.lastStatusId : lastStatusId // ignore: cast_nullable_to_non_nullable
as String?,lastStatus: freezed == lastStatus ? _self.lastStatus : lastStatus // ignore: cast_nullable_to_non_nullable
as String?,mentioned: null == mentioned ? _self.mentioned : mentioned // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of InboxEntry
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$LastMessageCopyWith<$Res>? get lastMessage {
    if (_self.lastMessage == null) {
    return null;
  }

  return $LastMessageCopyWith<$Res>(_self.lastMessage!, (value) {
    return _then(_self.copyWith(lastMessage: value));
  });
}
}

/// @nodoc
mixin _$ChatInfo {

 String get id; ChatType get type; List<String> get members; List<String> get admins; String? get groupName; String? get groupPhotoPath; String get description; bool get onlyAdminsCanSend; bool get onlyAdminsCanEditInfo; String? get createdBy; DateTime? get createdAt;/// Disappearing-messages timer in seconds (0 = off).
 int get disappearAfterSec;
/// Create a copy of ChatInfo
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChatInfoCopyWith<ChatInfo> get copyWith => _$ChatInfoCopyWithImpl<ChatInfo>(this as ChatInfo, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ChatInfo;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChatInfo&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.type, _this.type) || other.type == _this.type)&&const DeepCollectionEquality().equals(other.members, _this.members)&&const DeepCollectionEquality().equals(other.admins, _this.admins)&&(identical(other.groupName, _this.groupName) || other.groupName == _this.groupName)&&(identical(other.groupPhotoPath, _this.groupPhotoPath) || other.groupPhotoPath == _this.groupPhotoPath)&&(identical(other.description, _this.description) || other.description == _this.description)&&(identical(other.onlyAdminsCanSend, _this.onlyAdminsCanSend) || other.onlyAdminsCanSend == _this.onlyAdminsCanSend)&&(identical(other.onlyAdminsCanEditInfo, _this.onlyAdminsCanEditInfo) || other.onlyAdminsCanEditInfo == _this.onlyAdminsCanEditInfo)&&(identical(other.createdBy, _this.createdBy) || other.createdBy == _this.createdBy)&&(identical(other.createdAt, _this.createdAt) || other.createdAt == _this.createdAt)&&(identical(other.disappearAfterSec, _this.disappearAfterSec) || other.disappearAfterSec == _this.disappearAfterSec));
}


@override
int get hashCode {
  final _this = this as ChatInfo;
  return Object.hash(runtimeType,_this.id,_this.type,const DeepCollectionEquality().hash(_this.members),const DeepCollectionEquality().hash(_this.admins),_this.groupName,_this.groupPhotoPath,_this.description,_this.onlyAdminsCanSend,_this.onlyAdminsCanEditInfo,_this.createdBy,_this.createdAt,_this.disappearAfterSec);
}

@override
String toString() {
  final _this = this as ChatInfo;
  return 'ChatInfo(id: ${_this.id}, type: ${_this.type}, members: ${_this.members}, admins: ${_this.admins}, groupName: ${_this.groupName}, groupPhotoPath: ${_this.groupPhotoPath}, description: ${_this.description}, onlyAdminsCanSend: ${_this.onlyAdminsCanSend}, onlyAdminsCanEditInfo: ${_this.onlyAdminsCanEditInfo}, createdBy: ${_this.createdBy}, createdAt: ${_this.createdAt}, disappearAfterSec: ${_this.disappearAfterSec})';
}


}

/// @nodoc
abstract mixin class $ChatInfoCopyWith<$Res>  {
  factory $ChatInfoCopyWith(ChatInfo value, $Res Function(ChatInfo) _then) = _$ChatInfoCopyWithImpl;
@useResult
$Res call({
 String id, ChatType type, List<String> members, List<String> admins, String? groupName, String? groupPhotoPath, String description, bool onlyAdminsCanSend, bool onlyAdminsCanEditInfo, String? createdBy, DateTime? createdAt, int disappearAfterSec
});




}
/// @nodoc
class _$ChatInfoCopyWithImpl<$Res>
    implements $ChatInfoCopyWith<$Res> {
  _$ChatInfoCopyWithImpl(this._self, this._then);

  final ChatInfo _self;
  final $Res Function(ChatInfo) _then;

/// Create a copy of ChatInfo
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? type = null,Object? members = null,Object? admins = null,Object? groupName = freezed,Object? groupPhotoPath = freezed,Object? description = null,Object? onlyAdminsCanSend = null,Object? onlyAdminsCanEditInfo = null,Object? createdBy = freezed,Object? createdAt = freezed,Object? disappearAfterSec = null,}) {
  return _then(ChatInfo(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as ChatType,members: null == members ? _self.members : members // ignore: cast_nullable_to_non_nullable
as List<String>,admins: null == admins ? _self.admins : admins // ignore: cast_nullable_to_non_nullable
as List<String>,groupName: freezed == groupName ? _self.groupName : groupName // ignore: cast_nullable_to_non_nullable
as String?,groupPhotoPath: freezed == groupPhotoPath ? _self.groupPhotoPath : groupPhotoPath // ignore: cast_nullable_to_non_nullable
as String?,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,onlyAdminsCanSend: null == onlyAdminsCanSend ? _self.onlyAdminsCanSend : onlyAdminsCanSend // ignore: cast_nullable_to_non_nullable
as bool,onlyAdminsCanEditInfo: null == onlyAdminsCanEditInfo ? _self.onlyAdminsCanEditInfo : onlyAdminsCanEditInfo // ignore: cast_nullable_to_non_nullable
as bool,createdBy: freezed == createdBy ? _self.createdBy : createdBy // ignore: cast_nullable_to_non_nullable
as String?,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,disappearAfterSec: null == disappearAfterSec ? _self.disappearAfterSec : disappearAfterSec // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [ChatInfo].
extension ChatInfoPatterns on ChatInfo {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ChatInfo value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ChatInfo() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ChatInfo value)  $default,){
final _that = this;
switch (_that) {
case _ChatInfo():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ChatInfo value)?  $default,){
final _that = this;
switch (_that) {
case _ChatInfo() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  ChatType type,  List<String> members,  List<String> admins,  String? groupName,  String? groupPhotoPath,  String description,  bool onlyAdminsCanSend,  bool onlyAdminsCanEditInfo,  String? createdBy,  DateTime? createdAt,  int disappearAfterSec)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ChatInfo() when $default != null:
return $default(_that.id,_that.type,_that.members,_that.admins,_that.groupName,_that.groupPhotoPath,_that.description,_that.onlyAdminsCanSend,_that.onlyAdminsCanEditInfo,_that.createdBy,_that.createdAt,_that.disappearAfterSec);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  ChatType type,  List<String> members,  List<String> admins,  String? groupName,  String? groupPhotoPath,  String description,  bool onlyAdminsCanSend,  bool onlyAdminsCanEditInfo,  String? createdBy,  DateTime? createdAt,  int disappearAfterSec)  $default,) {final _that = this;
switch (_that) {
case _ChatInfo():
return $default(_that.id,_that.type,_that.members,_that.admins,_that.groupName,_that.groupPhotoPath,_that.description,_that.onlyAdminsCanSend,_that.onlyAdminsCanEditInfo,_that.createdBy,_that.createdAt,_that.disappearAfterSec);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  ChatType type,  List<String> members,  List<String> admins,  String? groupName,  String? groupPhotoPath,  String description,  bool onlyAdminsCanSend,  bool onlyAdminsCanEditInfo,  String? createdBy,  DateTime? createdAt,  int disappearAfterSec)?  $default,) {final _that = this;
switch (_that) {
case _ChatInfo() when $default != null:
return $default(_that.id,_that.type,_that.members,_that.admins,_that.groupName,_that.groupPhotoPath,_that.description,_that.onlyAdminsCanSend,_that.onlyAdminsCanEditInfo,_that.createdBy,_that.createdAt,_that.disappearAfterSec);case _:
  return null;

}
}

}

/// @nodoc


class _ChatInfo extends ChatInfo {
  const _ChatInfo({required this.id, required this.type,  List<String> members = const <String>[],  List<String> admins = const <String>[], this.groupName, this.groupPhotoPath, this.description = '', this.onlyAdminsCanSend = false, this.onlyAdminsCanEditInfo = true, this.createdBy, this.createdAt, this.disappearAfterSec = 0}): _members = members,_admins = admins,super._();
  

@override final  String id;
@override final  ChatType type;
 final  List<String> _members;
@override@JsonKey() List<String> get members {
  if (_members is EqualUnmodifiableListView) return _members;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_members);
}

 final  List<String> _admins;
@override@JsonKey() List<String> get admins {
  if (_admins is EqualUnmodifiableListView) return _admins;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_admins);
}

@override final  String? groupName;
@override final  String? groupPhotoPath;
@override@JsonKey() final  String description;
@override@JsonKey() final  bool onlyAdminsCanSend;
@override@JsonKey() final  bool onlyAdminsCanEditInfo;
@override final  String? createdBy;
@override final  DateTime? createdAt;
/// Disappearing-messages timer in seconds (0 = off).
@override@JsonKey() final  int disappearAfterSec;

/// Create a copy of ChatInfo
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ChatInfoCopyWith<_ChatInfo> get copyWith => __$ChatInfoCopyWithImpl<_ChatInfo>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ChatInfo&&(identical(other.id, id) || other.id == id)&&(identical(other.type, type) || other.type == type)&&const DeepCollectionEquality().equals(other.members, _members)&&const DeepCollectionEquality().equals(other.admins, _admins)&&(identical(other.groupName, groupName) || other.groupName == groupName)&&(identical(other.groupPhotoPath, groupPhotoPath) || other.groupPhotoPath == groupPhotoPath)&&(identical(other.description, description) || other.description == description)&&(identical(other.onlyAdminsCanSend, onlyAdminsCanSend) || other.onlyAdminsCanSend == onlyAdminsCanSend)&&(identical(other.onlyAdminsCanEditInfo, onlyAdminsCanEditInfo) || other.onlyAdminsCanEditInfo == onlyAdminsCanEditInfo)&&(identical(other.createdBy, createdBy) || other.createdBy == createdBy)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.disappearAfterSec, disappearAfterSec) || other.disappearAfterSec == disappearAfterSec));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,type,const DeepCollectionEquality().hash(_members),const DeepCollectionEquality().hash(_admins),groupName,groupPhotoPath,description,onlyAdminsCanSend,onlyAdminsCanEditInfo,createdBy,createdAt,disappearAfterSec);
}

@override
String toString() {
    return 'ChatInfo(id: $id, type: $type, members: $members, admins: $admins, groupName: $groupName, groupPhotoPath: $groupPhotoPath, description: $description, onlyAdminsCanSend: $onlyAdminsCanSend, onlyAdminsCanEditInfo: $onlyAdminsCanEditInfo, createdBy: $createdBy, createdAt: $createdAt, disappearAfterSec: $disappearAfterSec)';
}


}

/// @nodoc
abstract mixin class _$ChatInfoCopyWith<$Res> implements $ChatInfoCopyWith<$Res> {
  factory _$ChatInfoCopyWith(_ChatInfo value, $Res Function(_ChatInfo) _then) = __$ChatInfoCopyWithImpl;
@override @useResult
$Res call({
 String id, ChatType type, List<String> members, List<String> admins, String? groupName, String? groupPhotoPath, String description, bool onlyAdminsCanSend, bool onlyAdminsCanEditInfo, String? createdBy, DateTime? createdAt, int disappearAfterSec
});




}
/// @nodoc
class __$ChatInfoCopyWithImpl<$Res>
    implements _$ChatInfoCopyWith<$Res> {
  __$ChatInfoCopyWithImpl(this._self, this._then);

  final _ChatInfo _self;
  final $Res Function(_ChatInfo) _then;

/// Create a copy of ChatInfo
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? type = null,Object? members = null,Object? admins = null,Object? groupName = freezed,Object? groupPhotoPath = freezed,Object? description = null,Object? onlyAdminsCanSend = null,Object? onlyAdminsCanEditInfo = null,Object? createdBy = freezed,Object? createdAt = freezed,Object? disappearAfterSec = null,}) {
  return _then(_ChatInfo(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as ChatType,members: null == members ? _self._members : members // ignore: cast_nullable_to_non_nullable
as List<String>,admins: null == admins ? _self._admins : admins // ignore: cast_nullable_to_non_nullable
as List<String>,groupName: freezed == groupName ? _self.groupName : groupName // ignore: cast_nullable_to_non_nullable
as String?,groupPhotoPath: freezed == groupPhotoPath ? _self.groupPhotoPath : groupPhotoPath // ignore: cast_nullable_to_non_nullable
as String?,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,onlyAdminsCanSend: null == onlyAdminsCanSend ? _self.onlyAdminsCanSend : onlyAdminsCanSend // ignore: cast_nullable_to_non_nullable
as bool,onlyAdminsCanEditInfo: null == onlyAdminsCanEditInfo ? _self.onlyAdminsCanEditInfo : onlyAdminsCanEditInfo // ignore: cast_nullable_to_non_nullable
as bool,createdBy: freezed == createdBy ? _self.createdBy : createdBy // ignore: cast_nullable_to_non_nullable
as String?,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,disappearAfterSec: null == disappearAfterSec ? _self.disappearAfterSec : disappearAfterSec // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc
mixin _$MediaInfo {

 String get path; String? get thumbPath; String? get fileName; int? get size; String? get mimeType; int? get durationMs; int? get width; int? get height; List<double> get waveform;
/// Create a copy of MediaInfo
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MediaInfoCopyWith<MediaInfo> get copyWith => _$MediaInfoCopyWithImpl<MediaInfo>(this as MediaInfo, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as MediaInfo;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MediaInfo&&(identical(other.path, _this.path) || other.path == _this.path)&&(identical(other.thumbPath, _this.thumbPath) || other.thumbPath == _this.thumbPath)&&(identical(other.fileName, _this.fileName) || other.fileName == _this.fileName)&&(identical(other.size, _this.size) || other.size == _this.size)&&(identical(other.mimeType, _this.mimeType) || other.mimeType == _this.mimeType)&&(identical(other.durationMs, _this.durationMs) || other.durationMs == _this.durationMs)&&(identical(other.width, _this.width) || other.width == _this.width)&&(identical(other.height, _this.height) || other.height == _this.height)&&const DeepCollectionEquality().equals(other.waveform, _this.waveform));
}


@override
int get hashCode {
  final _this = this as MediaInfo;
  return Object.hash(runtimeType,_this.path,_this.thumbPath,_this.fileName,_this.size,_this.mimeType,_this.durationMs,_this.width,_this.height,const DeepCollectionEquality().hash(_this.waveform));
}

@override
String toString() {
  final _this = this as MediaInfo;
  return 'MediaInfo(path: ${_this.path}, thumbPath: ${_this.thumbPath}, fileName: ${_this.fileName}, size: ${_this.size}, mimeType: ${_this.mimeType}, durationMs: ${_this.durationMs}, width: ${_this.width}, height: ${_this.height}, waveform: ${_this.waveform})';
}


}

/// @nodoc
abstract mixin class $MediaInfoCopyWith<$Res>  {
  factory $MediaInfoCopyWith(MediaInfo value, $Res Function(MediaInfo) _then) = _$MediaInfoCopyWithImpl;
@useResult
$Res call({
 String path, String? thumbPath, String? fileName, int? size, String? mimeType, int? durationMs, int? width, int? height, List<double> waveform
});




}
/// @nodoc
class _$MediaInfoCopyWithImpl<$Res>
    implements $MediaInfoCopyWith<$Res> {
  _$MediaInfoCopyWithImpl(this._self, this._then);

  final MediaInfo _self;
  final $Res Function(MediaInfo) _then;

/// Create a copy of MediaInfo
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? path = null,Object? thumbPath = freezed,Object? fileName = freezed,Object? size = freezed,Object? mimeType = freezed,Object? durationMs = freezed,Object? width = freezed,Object? height = freezed,Object? waveform = null,}) {
  return _then(MediaInfo(
path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,thumbPath: freezed == thumbPath ? _self.thumbPath : thumbPath // ignore: cast_nullable_to_non_nullable
as String?,fileName: freezed == fileName ? _self.fileName : fileName // ignore: cast_nullable_to_non_nullable
as String?,size: freezed == size ? _self.size : size // ignore: cast_nullable_to_non_nullable
as int?,mimeType: freezed == mimeType ? _self.mimeType : mimeType // ignore: cast_nullable_to_non_nullable
as String?,durationMs: freezed == durationMs ? _self.durationMs : durationMs // ignore: cast_nullable_to_non_nullable
as int?,width: freezed == width ? _self.width : width // ignore: cast_nullable_to_non_nullable
as int?,height: freezed == height ? _self.height : height // ignore: cast_nullable_to_non_nullable
as int?,waveform: null == waveform ? _self.waveform : waveform // ignore: cast_nullable_to_non_nullable
as List<double>,
  ));
}

}


/// Adds pattern-matching-related methods to [MediaInfo].
extension MediaInfoPatterns on MediaInfo {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _MediaInfo value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _MediaInfo() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _MediaInfo value)  $default,){
final _that = this;
switch (_that) {
case _MediaInfo():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _MediaInfo value)?  $default,){
final _that = this;
switch (_that) {
case _MediaInfo() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String path,  String? thumbPath,  String? fileName,  int? size,  String? mimeType,  int? durationMs,  int? width,  int? height,  List<double> waveform)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _MediaInfo() when $default != null:
return $default(_that.path,_that.thumbPath,_that.fileName,_that.size,_that.mimeType,_that.durationMs,_that.width,_that.height,_that.waveform);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String path,  String? thumbPath,  String? fileName,  int? size,  String? mimeType,  int? durationMs,  int? width,  int? height,  List<double> waveform)  $default,) {final _that = this;
switch (_that) {
case _MediaInfo():
return $default(_that.path,_that.thumbPath,_that.fileName,_that.size,_that.mimeType,_that.durationMs,_that.width,_that.height,_that.waveform);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String path,  String? thumbPath,  String? fileName,  int? size,  String? mimeType,  int? durationMs,  int? width,  int? height,  List<double> waveform)?  $default,) {final _that = this;
switch (_that) {
case _MediaInfo() when $default != null:
return $default(_that.path,_that.thumbPath,_that.fileName,_that.size,_that.mimeType,_that.durationMs,_that.width,_that.height,_that.waveform);case _:
  return null;

}
}

}

/// @nodoc


class _MediaInfo extends MediaInfo {
  const _MediaInfo({required this.path, this.thumbPath, this.fileName, this.size, this.mimeType, this.durationMs, this.width, this.height,  List<double> waveform = const <double>[]}): _waveform = waveform,super._();
  

@override final  String path;
@override final  String? thumbPath;
@override final  String? fileName;
@override final  int? size;
@override final  String? mimeType;
@override final  int? durationMs;
@override final  int? width;
@override final  int? height;
 final  List<double> _waveform;
@override@JsonKey() List<double> get waveform {
  if (_waveform is EqualUnmodifiableListView) return _waveform;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_waveform);
}


/// Create a copy of MediaInfo
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$MediaInfoCopyWith<_MediaInfo> get copyWith => __$MediaInfoCopyWithImpl<_MediaInfo>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _MediaInfo&&(identical(other.path, path) || other.path == path)&&(identical(other.thumbPath, thumbPath) || other.thumbPath == thumbPath)&&(identical(other.fileName, fileName) || other.fileName == fileName)&&(identical(other.size, size) || other.size == size)&&(identical(other.mimeType, mimeType) || other.mimeType == mimeType)&&(identical(other.durationMs, durationMs) || other.durationMs == durationMs)&&(identical(other.width, width) || other.width == width)&&(identical(other.height, height) || other.height == height)&&const DeepCollectionEquality().equals(other.waveform, _waveform));
}


@override
int get hashCode {
    return Object.hash(runtimeType,path,thumbPath,fileName,size,mimeType,durationMs,width,height,const DeepCollectionEquality().hash(_waveform));
}

@override
String toString() {
    return 'MediaInfo(path: $path, thumbPath: $thumbPath, fileName: $fileName, size: $size, mimeType: $mimeType, durationMs: $durationMs, width: $width, height: $height, waveform: $waveform)';
}


}

/// @nodoc
abstract mixin class _$MediaInfoCopyWith<$Res> implements $MediaInfoCopyWith<$Res> {
  factory _$MediaInfoCopyWith(_MediaInfo value, $Res Function(_MediaInfo) _then) = __$MediaInfoCopyWithImpl;
@override @useResult
$Res call({
 String path, String? thumbPath, String? fileName, int? size, String? mimeType, int? durationMs, int? width, int? height, List<double> waveform
});




}
/// @nodoc
class __$MediaInfoCopyWithImpl<$Res>
    implements _$MediaInfoCopyWith<$Res> {
  __$MediaInfoCopyWithImpl(this._self, this._then);

  final _MediaInfo _self;
  final $Res Function(_MediaInfo) _then;

/// Create a copy of MediaInfo
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? path = null,Object? thumbPath = freezed,Object? fileName = freezed,Object? size = freezed,Object? mimeType = freezed,Object? durationMs = freezed,Object? width = freezed,Object? height = freezed,Object? waveform = null,}) {
  return _then(_MediaInfo(
path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,thumbPath: freezed == thumbPath ? _self.thumbPath : thumbPath // ignore: cast_nullable_to_non_nullable
as String?,fileName: freezed == fileName ? _self.fileName : fileName // ignore: cast_nullable_to_non_nullable
as String?,size: freezed == size ? _self.size : size // ignore: cast_nullable_to_non_nullable
as int?,mimeType: freezed == mimeType ? _self.mimeType : mimeType // ignore: cast_nullable_to_non_nullable
as String?,durationMs: freezed == durationMs ? _self.durationMs : durationMs // ignore: cast_nullable_to_non_nullable
as int?,width: freezed == width ? _self.width : width // ignore: cast_nullable_to_non_nullable
as int?,height: freezed == height ? _self.height : height // ignore: cast_nullable_to_non_nullable
as int?,waveform: null == waveform ? _self._waveform : waveform // ignore: cast_nullable_to_non_nullable
as List<double>,
  ));
}


}

/// @nodoc
mixin _$ReplyRef {

 String get messageId; String get senderId; String get type; String? get text;
/// Create a copy of ReplyRef
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ReplyRefCopyWith<ReplyRef> get copyWith => _$ReplyRefCopyWithImpl<ReplyRef>(this as ReplyRef, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ReplyRef;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ReplyRef&&(identical(other.messageId, _this.messageId) || other.messageId == _this.messageId)&&(identical(other.senderId, _this.senderId) || other.senderId == _this.senderId)&&(identical(other.type, _this.type) || other.type == _this.type)&&(identical(other.text, _this.text) || other.text == _this.text));
}


@override
int get hashCode {
  final _this = this as ReplyRef;
  return Object.hash(runtimeType,_this.messageId,_this.senderId,_this.type,_this.text);
}

@override
String toString() {
  final _this = this as ReplyRef;
  return 'ReplyRef(messageId: ${_this.messageId}, senderId: ${_this.senderId}, type: ${_this.type}, text: ${_this.text})';
}


}

/// @nodoc
abstract mixin class $ReplyRefCopyWith<$Res>  {
  factory $ReplyRefCopyWith(ReplyRef value, $Res Function(ReplyRef) _then) = _$ReplyRefCopyWithImpl;
@useResult
$Res call({
 String messageId, String senderId, String type, String? text
});




}
/// @nodoc
class _$ReplyRefCopyWithImpl<$Res>
    implements $ReplyRefCopyWith<$Res> {
  _$ReplyRefCopyWithImpl(this._self, this._then);

  final ReplyRef _self;
  final $Res Function(ReplyRef) _then;

/// Create a copy of ReplyRef
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? messageId = null,Object? senderId = null,Object? type = null,Object? text = freezed,}) {
  return _then(ReplyRef(
messageId: null == messageId ? _self.messageId : messageId // ignore: cast_nullable_to_non_nullable
as String,senderId: null == senderId ? _self.senderId : senderId // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as String,text: freezed == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [ReplyRef].
extension ReplyRefPatterns on ReplyRef {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ReplyRef value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ReplyRef() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ReplyRef value)  $default,){
final _that = this;
switch (_that) {
case _ReplyRef():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ReplyRef value)?  $default,){
final _that = this;
switch (_that) {
case _ReplyRef() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String messageId,  String senderId,  String type,  String? text)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ReplyRef() when $default != null:
return $default(_that.messageId,_that.senderId,_that.type,_that.text);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String messageId,  String senderId,  String type,  String? text)  $default,) {final _that = this;
switch (_that) {
case _ReplyRef():
return $default(_that.messageId,_that.senderId,_that.type,_that.text);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String messageId,  String senderId,  String type,  String? text)?  $default,) {final _that = this;
switch (_that) {
case _ReplyRef() when $default != null:
return $default(_that.messageId,_that.senderId,_that.type,_that.text);case _:
  return null;

}
}

}

/// @nodoc


class _ReplyRef implements ReplyRef {
  const _ReplyRef({required this.messageId, required this.senderId, required this.type, this.text});
  

@override final  String messageId;
@override final  String senderId;
@override final  String type;
@override final  String? text;

/// Create a copy of ReplyRef
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ReplyRefCopyWith<_ReplyRef> get copyWith => __$ReplyRefCopyWithImpl<_ReplyRef>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ReplyRef&&(identical(other.messageId, messageId) || other.messageId == messageId)&&(identical(other.senderId, senderId) || other.senderId == senderId)&&(identical(other.type, type) || other.type == type)&&(identical(other.text, text) || other.text == text));
}


@override
int get hashCode {
    return Object.hash(runtimeType,messageId,senderId,type,text);
}

@override
String toString() {
    return 'ReplyRef(messageId: $messageId, senderId: $senderId, type: $type, text: $text)';
}


}

/// @nodoc
abstract mixin class _$ReplyRefCopyWith<$Res> implements $ReplyRefCopyWith<$Res> {
  factory _$ReplyRefCopyWith(_ReplyRef value, $Res Function(_ReplyRef) _then) = __$ReplyRefCopyWithImpl;
@override @useResult
$Res call({
 String messageId, String senderId, String type, String? text
});




}
/// @nodoc
class __$ReplyRefCopyWithImpl<$Res>
    implements _$ReplyRefCopyWith<$Res> {
  __$ReplyRefCopyWithImpl(this._self, this._then);

  final _ReplyRef _self;
  final $Res Function(_ReplyRef) _then;

/// Create a copy of ReplyRef
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? messageId = null,Object? senderId = null,Object? type = null,Object? text = freezed,}) {
  return _then(_ReplyRef(
messageId: null == messageId ? _self.messageId : messageId // ignore: cast_nullable_to_non_nullable
as String,senderId: null == senderId ? _self.senderId : senderId // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as String,text: freezed == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc
mixin _$PollOption {

 String get id; String get text;
/// Create a copy of PollOption
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PollOptionCopyWith<PollOption> get copyWith => _$PollOptionCopyWithImpl<PollOption>(this as PollOption, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as PollOption;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PollOption&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.text, _this.text) || other.text == _this.text));
}


@override
int get hashCode {
  final _this = this as PollOption;
  return Object.hash(runtimeType,_this.id,_this.text);
}

@override
String toString() {
  final _this = this as PollOption;
  return 'PollOption(id: ${_this.id}, text: ${_this.text})';
}


}

/// @nodoc
abstract mixin class $PollOptionCopyWith<$Res>  {
  factory $PollOptionCopyWith(PollOption value, $Res Function(PollOption) _then) = _$PollOptionCopyWithImpl;
@useResult
$Res call({
 String id, String text
});




}
/// @nodoc
class _$PollOptionCopyWithImpl<$Res>
    implements $PollOptionCopyWith<$Res> {
  _$PollOptionCopyWithImpl(this._self, this._then);

  final PollOption _self;
  final $Res Function(PollOption) _then;

/// Create a copy of PollOption
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? text = null,}) {
  return _then(PollOption(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [PollOption].
extension PollOptionPatterns on PollOption {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PollOption value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PollOption() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PollOption value)  $default,){
final _that = this;
switch (_that) {
case _PollOption():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PollOption value)?  $default,){
final _that = this;
switch (_that) {
case _PollOption() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String text)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PollOption() when $default != null:
return $default(_that.id,_that.text);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String text)  $default,) {final _that = this;
switch (_that) {
case _PollOption():
return $default(_that.id,_that.text);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String text)?  $default,) {final _that = this;
switch (_that) {
case _PollOption() when $default != null:
return $default(_that.id,_that.text);case _:
  return null;

}
}

}

/// @nodoc


class _PollOption implements PollOption {
  const _PollOption({required this.id, required this.text});
  

@override final  String id;
@override final  String text;

/// Create a copy of PollOption
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PollOptionCopyWith<_PollOption> get copyWith => __$PollOptionCopyWithImpl<_PollOption>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _PollOption&&(identical(other.id, id) || other.id == id)&&(identical(other.text, text) || other.text == text));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,text);
}

@override
String toString() {
    return 'PollOption(id: $id, text: $text)';
}


}

/// @nodoc
abstract mixin class _$PollOptionCopyWith<$Res> implements $PollOptionCopyWith<$Res> {
  factory _$PollOptionCopyWith(_PollOption value, $Res Function(_PollOption) _then) = __$PollOptionCopyWithImpl;
@override @useResult
$Res call({
 String id, String text
});




}
/// @nodoc
class __$PollOptionCopyWithImpl<$Res>
    implements _$PollOptionCopyWith<$Res> {
  __$PollOptionCopyWithImpl(this._self, this._then);

  final _PollOption _self;
  final $Res Function(_PollOption) _then;

/// Create a copy of PollOption
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? text = null,}) {
  return _then(_PollOption(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$Poll {

 String get question; List<PollOption> get options; bool get multiple;/// Nobody sees who voted for what (rules: members read only their own vote).
 bool get anonymous;/// Voters put the options in order (counted by instant runoff).
 bool get ranked;/// Voting stops then (rules refuse later votes).
 DateTime? get closesAt;
/// Create a copy of Poll
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PollCopyWith<Poll> get copyWith => _$PollCopyWithImpl<Poll>(this as Poll, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Poll;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Poll&&(identical(other.question, _this.question) || other.question == _this.question)&&const DeepCollectionEquality().equals(other.options, _this.options)&&(identical(other.multiple, _this.multiple) || other.multiple == _this.multiple)&&(identical(other.anonymous, _this.anonymous) || other.anonymous == _this.anonymous)&&(identical(other.ranked, _this.ranked) || other.ranked == _this.ranked)&&(identical(other.closesAt, _this.closesAt) || other.closesAt == _this.closesAt));
}


@override
int get hashCode {
  final _this = this as Poll;
  return Object.hash(runtimeType,_this.question,const DeepCollectionEquality().hash(_this.options),_this.multiple,_this.anonymous,_this.ranked,_this.closesAt);
}

@override
String toString() {
  final _this = this as Poll;
  return 'Poll(question: ${_this.question}, options: ${_this.options}, multiple: ${_this.multiple}, anonymous: ${_this.anonymous}, ranked: ${_this.ranked}, closesAt: ${_this.closesAt})';
}


}

/// @nodoc
abstract mixin class $PollCopyWith<$Res>  {
  factory $PollCopyWith(Poll value, $Res Function(Poll) _then) = _$PollCopyWithImpl;
@useResult
$Res call({
 String question, List<PollOption> options, bool multiple, bool anonymous, bool ranked, DateTime? closesAt
});




}
/// @nodoc
class _$PollCopyWithImpl<$Res>
    implements $PollCopyWith<$Res> {
  _$PollCopyWithImpl(this._self, this._then);

  final Poll _self;
  final $Res Function(Poll) _then;

/// Create a copy of Poll
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? question = null,Object? options = null,Object? multiple = null,Object? anonymous = null,Object? ranked = null,Object? closesAt = freezed,}) {
  return _then(Poll(
question: null == question ? _self.question : question // ignore: cast_nullable_to_non_nullable
as String,options: null == options ? _self.options : options // ignore: cast_nullable_to_non_nullable
as List<PollOption>,multiple: null == multiple ? _self.multiple : multiple // ignore: cast_nullable_to_non_nullable
as bool,anonymous: null == anonymous ? _self.anonymous : anonymous // ignore: cast_nullable_to_non_nullable
as bool,ranked: null == ranked ? _self.ranked : ranked // ignore: cast_nullable_to_non_nullable
as bool,closesAt: freezed == closesAt ? _self.closesAt : closesAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [Poll].
extension PollPatterns on Poll {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Poll value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Poll() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Poll value)  $default,){
final _that = this;
switch (_that) {
case _Poll():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Poll value)?  $default,){
final _that = this;
switch (_that) {
case _Poll() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String question,  List<PollOption> options,  bool multiple,  bool anonymous,  bool ranked,  DateTime? closesAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Poll() when $default != null:
return $default(_that.question,_that.options,_that.multiple,_that.anonymous,_that.ranked,_that.closesAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String question,  List<PollOption> options,  bool multiple,  bool anonymous,  bool ranked,  DateTime? closesAt)  $default,) {final _that = this;
switch (_that) {
case _Poll():
return $default(_that.question,_that.options,_that.multiple,_that.anonymous,_that.ranked,_that.closesAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String question,  List<PollOption> options,  bool multiple,  bool anonymous,  bool ranked,  DateTime? closesAt)?  $default,) {final _that = this;
switch (_that) {
case _Poll() when $default != null:
return $default(_that.question,_that.options,_that.multiple,_that.anonymous,_that.ranked,_that.closesAt);case _:
  return null;

}
}

}

/// @nodoc


class _Poll implements Poll {
  const _Poll({required this.question, required  List<PollOption> options, this.multiple = false, this.anonymous = false, this.ranked = false, this.closesAt}): _options = options;
  

@override final  String question;
 final  List<PollOption> _options;
@override List<PollOption> get options {
  if (_options is EqualUnmodifiableListView) return _options;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_options);
}

@override@JsonKey() final  bool multiple;
/// Nobody sees who voted for what (rules: members read only their own vote).
@override@JsonKey() final  bool anonymous;
/// Voters put the options in order (counted by instant runoff).
@override@JsonKey() final  bool ranked;
/// Voting stops then (rules refuse later votes).
@override final  DateTime? closesAt;

/// Create a copy of Poll
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PollCopyWith<_Poll> get copyWith => __$PollCopyWithImpl<_Poll>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Poll&&(identical(other.question, question) || other.question == question)&&const DeepCollectionEquality().equals(other.options, _options)&&(identical(other.multiple, multiple) || other.multiple == multiple)&&(identical(other.anonymous, anonymous) || other.anonymous == anonymous)&&(identical(other.ranked, ranked) || other.ranked == ranked)&&(identical(other.closesAt, closesAt) || other.closesAt == closesAt));
}


@override
int get hashCode {
    return Object.hash(runtimeType,question,const DeepCollectionEquality().hash(_options),multiple,anonymous,ranked,closesAt);
}

@override
String toString() {
    return 'Poll(question: $question, options: $options, multiple: $multiple, anonymous: $anonymous, ranked: $ranked, closesAt: $closesAt)';
}


}

/// @nodoc
abstract mixin class _$PollCopyWith<$Res> implements $PollCopyWith<$Res> {
  factory _$PollCopyWith(_Poll value, $Res Function(_Poll) _then) = __$PollCopyWithImpl;
@override @useResult
$Res call({
 String question, List<PollOption> options, bool multiple, bool anonymous, bool ranked, DateTime? closesAt
});




}
/// @nodoc
class __$PollCopyWithImpl<$Res>
    implements _$PollCopyWith<$Res> {
  __$PollCopyWithImpl(this._self, this._then);

  final _Poll _self;
  final $Res Function(_Poll) _then;

/// Create a copy of Poll
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? question = null,Object? options = null,Object? multiple = null,Object? anonymous = null,Object? ranked = null,Object? closesAt = freezed,}) {
  return _then(_Poll(
question: null == question ? _self.question : question // ignore: cast_nullable_to_non_nullable
as String,options: null == options ? _self._options : options // ignore: cast_nullable_to_non_nullable
as List<PollOption>,multiple: null == multiple ? _self.multiple : multiple // ignore: cast_nullable_to_non_nullable
as bool,anonymous: null == anonymous ? _self.anonymous : anonymous // ignore: cast_nullable_to_non_nullable
as bool,ranked: null == ranked ? _self.ranked : ranked // ignore: cast_nullable_to_non_nullable
as bool,closesAt: freezed == closesAt ? _self.closesAt : closesAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}

/// @nodoc
mixin _$ChatMessage {

 String get id; String get chatId; String get senderId; MessageType get type; String? get subtype; String? get text; MediaInfo? get media; ReplyRef? get replyTo; bool get forwarded; Map<String, dynamic>? get location; Map<String, dynamic>? get contact; Poll? get poll; Map<String, dynamic>? get catalogItem; Map<String, dynamic>? get order; Map<String, dynamic>? get meeting; Map<String, dynamic>? get call; Map<String, dynamic>? get statusReply;/// Sticker (type sticker): {path, kind, w, h, startMs, endMs}.
 Map<String, dynamic>? get sticker;/// GIF (type gif): {url, previewUrl, w, h, provider, id}. Tenor files only (rules).
 Map<String, dynamic>? get gif;/// Poll results kept by the server (functions onPollVoteWritten); see poll_results.dart.
 Map<String, dynamic>? get pollTally;/// When the chat's disappearing timer deletes this message (set by the server).
 DateTime? get expiresAt; DateTime? get createdAt; bool get edited; bool get deletedForEveryone; List<String> get deletedFor; Map<String, DateTime> get deliveredTo; Map<String, DateTime> get readBy; Map<String, String> get reactions;/// Pinned to the top of the chat (any member can pin or unpin).
 DateTime? get pinnedAt;/// Voice note the recipient can play only once (WhatsApp "view once").
 bool get viewOnce;/// Server-set: the same text went to many chats (functions scam.ts). Shows a caution.
 bool get suspected;/// Who played a view-once note, and when (set by each recipient).
 Map<String, DateTime> get openedBy;/// Who played a voice message, and when (always reported, WhatsApp).
 Map<String, DateTime> get playedBy;/// Photos and videos sent together (one grid bubble, WhatsApp album).
 String? get albumId;/// Task list (type tasks): {title, items: [{id, text}], expiresAt}.
 Map<String, dynamic>? get tasks;/// Shared reminder (type reminder): {title, note, at, everyone}. The
/// functions add it to the reminders of everyone it is for, so ChitChat
/// Calendar messages them before it.
 Map<String, dynamic>? get reminder;/// Task list: itemId -> {by, at} (set by the toggleTask function).
 Map<String, dynamic> get taskDone;/// Progress note (type tasks, subtype update): {messageId, title, items, done, total}.
 Map<String, dynamic>? get taskRef;/// Not yet acknowledged by the server (offline / in flight).
 bool get pending;/// A hidden group message (chats/{chatId}/hidden): only these members
/// receive it, the sender included. Empty for normal messages.
 List<String> get audience;
/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChatMessageCopyWith<ChatMessage> get copyWith => _$ChatMessageCopyWithImpl<ChatMessage>(this as ChatMessage, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ChatMessage;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChatMessage&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.chatId, _this.chatId) || other.chatId == _this.chatId)&&(identical(other.senderId, _this.senderId) || other.senderId == _this.senderId)&&(identical(other.type, _this.type) || other.type == _this.type)&&(identical(other.subtype, _this.subtype) || other.subtype == _this.subtype)&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.media, _this.media) || other.media == _this.media)&&(identical(other.replyTo, _this.replyTo) || other.replyTo == _this.replyTo)&&(identical(other.forwarded, _this.forwarded) || other.forwarded == _this.forwarded)&&const DeepCollectionEquality().equals(other.location, _this.location)&&const DeepCollectionEquality().equals(other.contact, _this.contact)&&(identical(other.poll, _this.poll) || other.poll == _this.poll)&&const DeepCollectionEquality().equals(other.catalogItem, _this.catalogItem)&&const DeepCollectionEquality().equals(other.order, _this.order)&&const DeepCollectionEquality().equals(other.meeting, _this.meeting)&&const DeepCollectionEquality().equals(other.call, _this.call)&&const DeepCollectionEquality().equals(other.statusReply, _this.statusReply)&&const DeepCollectionEquality().equals(other.sticker, _this.sticker)&&const DeepCollectionEquality().equals(other.gif, _this.gif)&&const DeepCollectionEquality().equals(other.pollTally, _this.pollTally)&&(identical(other.expiresAt, _this.expiresAt) || other.expiresAt == _this.expiresAt)&&(identical(other.createdAt, _this.createdAt) || other.createdAt == _this.createdAt)&&(identical(other.edited, _this.edited) || other.edited == _this.edited)&&(identical(other.deletedForEveryone, _this.deletedForEveryone) || other.deletedForEveryone == _this.deletedForEveryone)&&const DeepCollectionEquality().equals(other.deletedFor, _this.deletedFor)&&const DeepCollectionEquality().equals(other.deliveredTo, _this.deliveredTo)&&const DeepCollectionEquality().equals(other.readBy, _this.readBy)&&const DeepCollectionEquality().equals(other.reactions, _this.reactions)&&(identical(other.pinnedAt, _this.pinnedAt) || other.pinnedAt == _this.pinnedAt)&&(identical(other.viewOnce, _this.viewOnce) || other.viewOnce == _this.viewOnce)&&(identical(other.suspected, _this.suspected) || other.suspected == _this.suspected)&&const DeepCollectionEquality().equals(other.openedBy, _this.openedBy)&&const DeepCollectionEquality().equals(other.playedBy, _this.playedBy)&&(identical(other.albumId, _this.albumId) || other.albumId == _this.albumId)&&const DeepCollectionEquality().equals(other.tasks, _this.tasks)&&const DeepCollectionEquality().equals(other.reminder, _this.reminder)&&const DeepCollectionEquality().equals(other.taskDone, _this.taskDone)&&const DeepCollectionEquality().equals(other.taskRef, _this.taskRef)&&(identical(other.pending, _this.pending) || other.pending == _this.pending)&&const DeepCollectionEquality().equals(other.audience, _this.audience));
}


@override
int get hashCode {
  final _this = this as ChatMessage;
  return Object.hashAll([runtimeType,_this.id,_this.chatId,_this.senderId,_this.type,_this.subtype,_this.text,_this.media,_this.replyTo,_this.forwarded,const DeepCollectionEquality().hash(_this.location),const DeepCollectionEquality().hash(_this.contact),_this.poll,const DeepCollectionEquality().hash(_this.catalogItem),const DeepCollectionEquality().hash(_this.order),const DeepCollectionEquality().hash(_this.meeting),const DeepCollectionEquality().hash(_this.call),const DeepCollectionEquality().hash(_this.statusReply),const DeepCollectionEquality().hash(_this.sticker),const DeepCollectionEquality().hash(_this.gif),const DeepCollectionEquality().hash(_this.pollTally),_this.expiresAt,_this.createdAt,_this.edited,_this.deletedForEveryone,const DeepCollectionEquality().hash(_this.deletedFor),const DeepCollectionEquality().hash(_this.deliveredTo),const DeepCollectionEquality().hash(_this.readBy),const DeepCollectionEquality().hash(_this.reactions),_this.pinnedAt,_this.viewOnce,_this.suspected,const DeepCollectionEquality().hash(_this.openedBy),const DeepCollectionEquality().hash(_this.playedBy),_this.albumId,const DeepCollectionEquality().hash(_this.tasks),const DeepCollectionEquality().hash(_this.reminder),const DeepCollectionEquality().hash(_this.taskDone),const DeepCollectionEquality().hash(_this.taskRef),_this.pending,const DeepCollectionEquality().hash(_this.audience)]);
}

@override
String toString() {
  final _this = this as ChatMessage;
  return 'ChatMessage(id: ${_this.id}, chatId: ${_this.chatId}, senderId: ${_this.senderId}, type: ${_this.type}, subtype: ${_this.subtype}, text: ${_this.text}, media: ${_this.media}, replyTo: ${_this.replyTo}, forwarded: ${_this.forwarded}, location: ${_this.location}, contact: ${_this.contact}, poll: ${_this.poll}, catalogItem: ${_this.catalogItem}, order: ${_this.order}, meeting: ${_this.meeting}, call: ${_this.call}, statusReply: ${_this.statusReply}, sticker: ${_this.sticker}, gif: ${_this.gif}, pollTally: ${_this.pollTally}, expiresAt: ${_this.expiresAt}, createdAt: ${_this.createdAt}, edited: ${_this.edited}, deletedForEveryone: ${_this.deletedForEveryone}, deletedFor: ${_this.deletedFor}, deliveredTo: ${_this.deliveredTo}, readBy: ${_this.readBy}, reactions: ${_this.reactions}, pinnedAt: ${_this.pinnedAt}, viewOnce: ${_this.viewOnce}, suspected: ${_this.suspected}, openedBy: ${_this.openedBy}, playedBy: ${_this.playedBy}, albumId: ${_this.albumId}, tasks: ${_this.tasks}, reminder: ${_this.reminder}, taskDone: ${_this.taskDone}, taskRef: ${_this.taskRef}, pending: ${_this.pending}, audience: ${_this.audience})';
}


}

/// @nodoc
abstract mixin class $ChatMessageCopyWith<$Res>  {
  factory $ChatMessageCopyWith(ChatMessage value, $Res Function(ChatMessage) _then) = _$ChatMessageCopyWithImpl;
@useResult
$Res call({
 String id, String chatId, String senderId, MessageType type, String? subtype, String? text, MediaInfo? media, ReplyRef? replyTo, bool forwarded, Map<String, dynamic>? location, Map<String, dynamic>? contact, Poll? poll, Map<String, dynamic>? catalogItem, Map<String, dynamic>? order, Map<String, dynamic>? meeting, Map<String, dynamic>? call, Map<String, dynamic>? statusReply, Map<String, dynamic>? sticker, Map<String, dynamic>? gif, Map<String, dynamic>? pollTally, DateTime? expiresAt, DateTime? createdAt, bool edited, bool deletedForEveryone, List<String> deletedFor, Map<String, DateTime> deliveredTo, Map<String, DateTime> readBy, Map<String, String> reactions, DateTime? pinnedAt, bool viewOnce, bool suspected, Map<String, DateTime> openedBy, Map<String, DateTime> playedBy, String? albumId, Map<String, dynamic>? tasks, Map<String, dynamic>? reminder, Map<String, dynamic> taskDone, Map<String, dynamic>? taskRef, bool pending, List<String> audience
});


$MediaInfoCopyWith<$Res>? get media;$ReplyRefCopyWith<$Res>? get replyTo;$PollCopyWith<$Res>? get poll;

}
/// @nodoc
class _$ChatMessageCopyWithImpl<$Res>
    implements $ChatMessageCopyWith<$Res> {
  _$ChatMessageCopyWithImpl(this._self, this._then);

  final ChatMessage _self;
  final $Res Function(ChatMessage) _then;

/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? chatId = null,Object? senderId = null,Object? type = null,Object? subtype = freezed,Object? text = freezed,Object? media = freezed,Object? replyTo = freezed,Object? forwarded = null,Object? location = freezed,Object? contact = freezed,Object? poll = freezed,Object? catalogItem = freezed,Object? order = freezed,Object? meeting = freezed,Object? call = freezed,Object? statusReply = freezed,Object? sticker = freezed,Object? gif = freezed,Object? pollTally = freezed,Object? expiresAt = freezed,Object? createdAt = freezed,Object? edited = null,Object? deletedForEveryone = null,Object? deletedFor = null,Object? deliveredTo = null,Object? readBy = null,Object? reactions = null,Object? pinnedAt = freezed,Object? viewOnce = null,Object? suspected = null,Object? openedBy = null,Object? playedBy = null,Object? albumId = freezed,Object? tasks = freezed,Object? reminder = freezed,Object? taskDone = null,Object? taskRef = freezed,Object? pending = null,Object? audience = null,}) {
  return _then(ChatMessage(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,chatId: null == chatId ? _self.chatId : chatId // ignore: cast_nullable_to_non_nullable
as String,senderId: null == senderId ? _self.senderId : senderId // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as MessageType,subtype: freezed == subtype ? _self.subtype : subtype // ignore: cast_nullable_to_non_nullable
as String?,text: freezed == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String?,media: freezed == media ? _self.media : media // ignore: cast_nullable_to_non_nullable
as MediaInfo?,replyTo: freezed == replyTo ? _self.replyTo : replyTo // ignore: cast_nullable_to_non_nullable
as ReplyRef?,forwarded: null == forwarded ? _self.forwarded : forwarded // ignore: cast_nullable_to_non_nullable
as bool,location: freezed == location ? _self.location : location // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,contact: freezed == contact ? _self.contact : contact // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,poll: freezed == poll ? _self.poll : poll // ignore: cast_nullable_to_non_nullable
as Poll?,catalogItem: freezed == catalogItem ? _self.catalogItem : catalogItem // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,order: freezed == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,meeting: freezed == meeting ? _self.meeting : meeting // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,call: freezed == call ? _self.call : call // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,statusReply: freezed == statusReply ? _self.statusReply : statusReply // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,sticker: freezed == sticker ? _self.sticker : sticker // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,gif: freezed == gif ? _self.gif : gif // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,pollTally: freezed == pollTally ? _self.pollTally : pollTally // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,expiresAt: freezed == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,edited: null == edited ? _self.edited : edited // ignore: cast_nullable_to_non_nullable
as bool,deletedForEveryone: null == deletedForEveryone ? _self.deletedForEveryone : deletedForEveryone // ignore: cast_nullable_to_non_nullable
as bool,deletedFor: null == deletedFor ? _self.deletedFor : deletedFor // ignore: cast_nullable_to_non_nullable
as List<String>,deliveredTo: null == deliveredTo ? _self.deliveredTo : deliveredTo // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,readBy: null == readBy ? _self.readBy : readBy // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,reactions: null == reactions ? _self.reactions : reactions // ignore: cast_nullable_to_non_nullable
as Map<String, String>,pinnedAt: freezed == pinnedAt ? _self.pinnedAt : pinnedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,viewOnce: null == viewOnce ? _self.viewOnce : viewOnce // ignore: cast_nullable_to_non_nullable
as bool,suspected: null == suspected ? _self.suspected : suspected // ignore: cast_nullable_to_non_nullable
as bool,openedBy: null == openedBy ? _self.openedBy : openedBy // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,playedBy: null == playedBy ? _self.playedBy : playedBy // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,albumId: freezed == albumId ? _self.albumId : albumId // ignore: cast_nullable_to_non_nullable
as String?,tasks: freezed == tasks ? _self.tasks : tasks // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,reminder: freezed == reminder ? _self.reminder : reminder // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,taskDone: null == taskDone ? _self.taskDone : taskDone // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>,taskRef: freezed == taskRef ? _self.taskRef : taskRef // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,pending: null == pending ? _self.pending : pending // ignore: cast_nullable_to_non_nullable
as bool,audience: null == audience ? _self.audience : audience // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}
/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$MediaInfoCopyWith<$Res>? get media {
    if (_self.media == null) {
    return null;
  }

  return $MediaInfoCopyWith<$Res>(_self.media!, (value) {
    return _then(_self.copyWith(media: value));
  });
}/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ReplyRefCopyWith<$Res>? get replyTo {
    if (_self.replyTo == null) {
    return null;
  }

  return $ReplyRefCopyWith<$Res>(_self.replyTo!, (value) {
    return _then(_self.copyWith(replyTo: value));
  });
}/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PollCopyWith<$Res>? get poll {
    if (_self.poll == null) {
    return null;
  }

  return $PollCopyWith<$Res>(_self.poll!, (value) {
    return _then(_self.copyWith(poll: value));
  });
}
}


/// Adds pattern-matching-related methods to [ChatMessage].
extension ChatMessagePatterns on ChatMessage {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ChatMessage value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ChatMessage value)  $default,){
final _that = this;
switch (_that) {
case _ChatMessage():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ChatMessage value)?  $default,){
final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String chatId,  String senderId,  MessageType type,  String? subtype,  String? text,  MediaInfo? media,  ReplyRef? replyTo,  bool forwarded,  Map<String, dynamic>? location,  Map<String, dynamic>? contact,  Poll? poll,  Map<String, dynamic>? catalogItem,  Map<String, dynamic>? order,  Map<String, dynamic>? meeting,  Map<String, dynamic>? call,  Map<String, dynamic>? statusReply,  Map<String, dynamic>? sticker,  Map<String, dynamic>? gif,  Map<String, dynamic>? pollTally,  DateTime? expiresAt,  DateTime? createdAt,  bool edited,  bool deletedForEveryone,  List<String> deletedFor,  Map<String, DateTime> deliveredTo,  Map<String, DateTime> readBy,  Map<String, String> reactions,  DateTime? pinnedAt,  bool viewOnce,  bool suspected,  Map<String, DateTime> openedBy,  Map<String, DateTime> playedBy,  String? albumId,  Map<String, dynamic>? tasks,  Map<String, dynamic>? reminder,  Map<String, dynamic> taskDone,  Map<String, dynamic>? taskRef,  bool pending,  List<String> audience)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
return $default(_that.id,_that.chatId,_that.senderId,_that.type,_that.subtype,_that.text,_that.media,_that.replyTo,_that.forwarded,_that.location,_that.contact,_that.poll,_that.catalogItem,_that.order,_that.meeting,_that.call,_that.statusReply,_that.sticker,_that.gif,_that.pollTally,_that.expiresAt,_that.createdAt,_that.edited,_that.deletedForEveryone,_that.deletedFor,_that.deliveredTo,_that.readBy,_that.reactions,_that.pinnedAt,_that.viewOnce,_that.suspected,_that.openedBy,_that.playedBy,_that.albumId,_that.tasks,_that.reminder,_that.taskDone,_that.taskRef,_that.pending,_that.audience);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String chatId,  String senderId,  MessageType type,  String? subtype,  String? text,  MediaInfo? media,  ReplyRef? replyTo,  bool forwarded,  Map<String, dynamic>? location,  Map<String, dynamic>? contact,  Poll? poll,  Map<String, dynamic>? catalogItem,  Map<String, dynamic>? order,  Map<String, dynamic>? meeting,  Map<String, dynamic>? call,  Map<String, dynamic>? statusReply,  Map<String, dynamic>? sticker,  Map<String, dynamic>? gif,  Map<String, dynamic>? pollTally,  DateTime? expiresAt,  DateTime? createdAt,  bool edited,  bool deletedForEveryone,  List<String> deletedFor,  Map<String, DateTime> deliveredTo,  Map<String, DateTime> readBy,  Map<String, String> reactions,  DateTime? pinnedAt,  bool viewOnce,  bool suspected,  Map<String, DateTime> openedBy,  Map<String, DateTime> playedBy,  String? albumId,  Map<String, dynamic>? tasks,  Map<String, dynamic>? reminder,  Map<String, dynamic> taskDone,  Map<String, dynamic>? taskRef,  bool pending,  List<String> audience)  $default,) {final _that = this;
switch (_that) {
case _ChatMessage():
return $default(_that.id,_that.chatId,_that.senderId,_that.type,_that.subtype,_that.text,_that.media,_that.replyTo,_that.forwarded,_that.location,_that.contact,_that.poll,_that.catalogItem,_that.order,_that.meeting,_that.call,_that.statusReply,_that.sticker,_that.gif,_that.pollTally,_that.expiresAt,_that.createdAt,_that.edited,_that.deletedForEveryone,_that.deletedFor,_that.deliveredTo,_that.readBy,_that.reactions,_that.pinnedAt,_that.viewOnce,_that.suspected,_that.openedBy,_that.playedBy,_that.albumId,_that.tasks,_that.reminder,_that.taskDone,_that.taskRef,_that.pending,_that.audience);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String chatId,  String senderId,  MessageType type,  String? subtype,  String? text,  MediaInfo? media,  ReplyRef? replyTo,  bool forwarded,  Map<String, dynamic>? location,  Map<String, dynamic>? contact,  Poll? poll,  Map<String, dynamic>? catalogItem,  Map<String, dynamic>? order,  Map<String, dynamic>? meeting,  Map<String, dynamic>? call,  Map<String, dynamic>? statusReply,  Map<String, dynamic>? sticker,  Map<String, dynamic>? gif,  Map<String, dynamic>? pollTally,  DateTime? expiresAt,  DateTime? createdAt,  bool edited,  bool deletedForEveryone,  List<String> deletedFor,  Map<String, DateTime> deliveredTo,  Map<String, DateTime> readBy,  Map<String, String> reactions,  DateTime? pinnedAt,  bool viewOnce,  bool suspected,  Map<String, DateTime> openedBy,  Map<String, DateTime> playedBy,  String? albumId,  Map<String, dynamic>? tasks,  Map<String, dynamic>? reminder,  Map<String, dynamic> taskDone,  Map<String, dynamic>? taskRef,  bool pending,  List<String> audience)?  $default,) {final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
return $default(_that.id,_that.chatId,_that.senderId,_that.type,_that.subtype,_that.text,_that.media,_that.replyTo,_that.forwarded,_that.location,_that.contact,_that.poll,_that.catalogItem,_that.order,_that.meeting,_that.call,_that.statusReply,_that.sticker,_that.gif,_that.pollTally,_that.expiresAt,_that.createdAt,_that.edited,_that.deletedForEveryone,_that.deletedFor,_that.deliveredTo,_that.readBy,_that.reactions,_that.pinnedAt,_that.viewOnce,_that.suspected,_that.openedBy,_that.playedBy,_that.albumId,_that.tasks,_that.reminder,_that.taskDone,_that.taskRef,_that.pending,_that.audience);case _:
  return null;

}
}

}

/// @nodoc


class _ChatMessage extends ChatMessage {
  const _ChatMessage({required this.id, required this.chatId, required this.senderId, required this.type, this.subtype, this.text, this.media, this.replyTo, this.forwarded = false,  Map<String, dynamic>? location,  Map<String, dynamic>? contact, this.poll,  Map<String, dynamic>? catalogItem,  Map<String, dynamic>? order,  Map<String, dynamic>? meeting,  Map<String, dynamic>? call,  Map<String, dynamic>? statusReply,  Map<String, dynamic>? sticker,  Map<String, dynamic>? gif,  Map<String, dynamic>? pollTally, this.expiresAt, this.createdAt, this.edited = false, this.deletedForEveryone = false,  List<String> deletedFor = const <String>[],  Map<String, DateTime> deliveredTo = const <String, DateTime>{},  Map<String, DateTime> readBy = const <String, DateTime>{},  Map<String, String> reactions = const <String, String>{}, this.pinnedAt, this.viewOnce = false, this.suspected = false,  Map<String, DateTime> openedBy = const <String, DateTime>{},  Map<String, DateTime> playedBy = const <String, DateTime>{}, this.albumId,  Map<String, dynamic>? tasks,  Map<String, dynamic>? reminder,  Map<String, dynamic> taskDone = const <String, dynamic>{},  Map<String, dynamic>? taskRef, this.pending = false,  List<String> audience = const <String>[]}): _location = location,_contact = contact,_catalogItem = catalogItem,_order = order,_meeting = meeting,_call = call,_statusReply = statusReply,_sticker = sticker,_gif = gif,_pollTally = pollTally,_deletedFor = deletedFor,_deliveredTo = deliveredTo,_readBy = readBy,_reactions = reactions,_openedBy = openedBy,_playedBy = playedBy,_tasks = tasks,_reminder = reminder,_taskDone = taskDone,_taskRef = taskRef,_audience = audience,super._();
  

@override final  String id;
@override final  String chatId;
@override final  String senderId;
@override final  MessageType type;
@override final  String? subtype;
@override final  String? text;
@override final  MediaInfo? media;
@override final  ReplyRef? replyTo;
@override@JsonKey() final  bool forwarded;
 final  Map<String, dynamic>? _location;
@override Map<String, dynamic>? get location {
  final value = _location;
  if (value == null) return null;
  if (_location is EqualUnmodifiableMapView) return _location;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Map<String, dynamic>? _contact;
@override Map<String, dynamic>? get contact {
  final value = _contact;
  if (value == null) return null;
  if (_contact is EqualUnmodifiableMapView) return _contact;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

@override final  Poll? poll;
 final  Map<String, dynamic>? _catalogItem;
@override Map<String, dynamic>? get catalogItem {
  final value = _catalogItem;
  if (value == null) return null;
  if (_catalogItem is EqualUnmodifiableMapView) return _catalogItem;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Map<String, dynamic>? _order;
@override Map<String, dynamic>? get order {
  final value = _order;
  if (value == null) return null;
  if (_order is EqualUnmodifiableMapView) return _order;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Map<String, dynamic>? _meeting;
@override Map<String, dynamic>? get meeting {
  final value = _meeting;
  if (value == null) return null;
  if (_meeting is EqualUnmodifiableMapView) return _meeting;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Map<String, dynamic>? _call;
@override Map<String, dynamic>? get call {
  final value = _call;
  if (value == null) return null;
  if (_call is EqualUnmodifiableMapView) return _call;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Map<String, dynamic>? _statusReply;
@override Map<String, dynamic>? get statusReply {
  final value = _statusReply;
  if (value == null) return null;
  if (_statusReply is EqualUnmodifiableMapView) return _statusReply;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// Sticker (type sticker): {path, kind, w, h, startMs, endMs}.
 final  Map<String, dynamic>? _sticker;
/// Sticker (type sticker): {path, kind, w, h, startMs, endMs}.
@override Map<String, dynamic>? get sticker {
  final value = _sticker;
  if (value == null) return null;
  if (_sticker is EqualUnmodifiableMapView) return _sticker;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// GIF (type gif): {url, previewUrl, w, h, provider, id}. Tenor files only (rules).
 final  Map<String, dynamic>? _gif;
/// GIF (type gif): {url, previewUrl, w, h, provider, id}. Tenor files only (rules).
@override Map<String, dynamic>? get gif {
  final value = _gif;
  if (value == null) return null;
  if (_gif is EqualUnmodifiableMapView) return _gif;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// Poll results kept by the server (functions onPollVoteWritten); see poll_results.dart.
 final  Map<String, dynamic>? _pollTally;
/// Poll results kept by the server (functions onPollVoteWritten); see poll_results.dart.
@override Map<String, dynamic>? get pollTally {
  final value = _pollTally;
  if (value == null) return null;
  if (_pollTally is EqualUnmodifiableMapView) return _pollTally;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// When the chat's disappearing timer deletes this message (set by the server).
@override final  DateTime? expiresAt;
@override final  DateTime? createdAt;
@override@JsonKey() final  bool edited;
@override@JsonKey() final  bool deletedForEveryone;
 final  List<String> _deletedFor;
@override@JsonKey() List<String> get deletedFor {
  if (_deletedFor is EqualUnmodifiableListView) return _deletedFor;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_deletedFor);
}

 final  Map<String, DateTime> _deliveredTo;
@override@JsonKey() Map<String, DateTime> get deliveredTo {
  if (_deliveredTo is EqualUnmodifiableMapView) return _deliveredTo;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_deliveredTo);
}

 final  Map<String, DateTime> _readBy;
@override@JsonKey() Map<String, DateTime> get readBy {
  if (_readBy is EqualUnmodifiableMapView) return _readBy;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_readBy);
}

 final  Map<String, String> _reactions;
@override@JsonKey() Map<String, String> get reactions {
  if (_reactions is EqualUnmodifiableMapView) return _reactions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_reactions);
}

/// Pinned to the top of the chat (any member can pin or unpin).
@override final  DateTime? pinnedAt;
/// Voice note the recipient can play only once (WhatsApp "view once").
@override@JsonKey() final  bool viewOnce;
/// Server-set: the same text went to many chats (functions scam.ts). Shows a caution.
@override@JsonKey() final  bool suspected;
/// Who played a view-once note, and when (set by each recipient).
 final  Map<String, DateTime> _openedBy;
/// Who played a view-once note, and when (set by each recipient).
@override@JsonKey() Map<String, DateTime> get openedBy {
  if (_openedBy is EqualUnmodifiableMapView) return _openedBy;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_openedBy);
}

/// Who played a voice message, and when (always reported, WhatsApp).
 final  Map<String, DateTime> _playedBy;
/// Who played a voice message, and when (always reported, WhatsApp).
@override@JsonKey() Map<String, DateTime> get playedBy {
  if (_playedBy is EqualUnmodifiableMapView) return _playedBy;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_playedBy);
}

/// Photos and videos sent together (one grid bubble, WhatsApp album).
@override final  String? albumId;
/// Task list (type tasks): {title, items: [{id, text}], expiresAt}.
 final  Map<String, dynamic>? _tasks;
/// Task list (type tasks): {title, items: [{id, text}], expiresAt}.
@override Map<String, dynamic>? get tasks {
  final value = _tasks;
  if (value == null) return null;
  if (_tasks is EqualUnmodifiableMapView) return _tasks;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// Shared reminder (type reminder): {title, note, at, everyone}. The
/// functions add it to the reminders of everyone it is for, so ChitChat
/// Calendar messages them before it.
 final  Map<String, dynamic>? _reminder;
/// Shared reminder (type reminder): {title, note, at, everyone}. The
/// functions add it to the reminders of everyone it is for, so ChitChat
/// Calendar messages them before it.
@override Map<String, dynamic>? get reminder {
  final value = _reminder;
  if (value == null) return null;
  if (_reminder is EqualUnmodifiableMapView) return _reminder;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// Task list: itemId -> {by, at} (set by the toggleTask function).
 final  Map<String, dynamic> _taskDone;
/// Task list: itemId -> {by, at} (set by the toggleTask function).
@override@JsonKey() Map<String, dynamic> get taskDone {
  if (_taskDone is EqualUnmodifiableMapView) return _taskDone;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_taskDone);
}

/// Progress note (type tasks, subtype update): {messageId, title, items, done, total}.
 final  Map<String, dynamic>? _taskRef;
/// Progress note (type tasks, subtype update): {messageId, title, items, done, total}.
@override Map<String, dynamic>? get taskRef {
  final value = _taskRef;
  if (value == null) return null;
  if (_taskRef is EqualUnmodifiableMapView) return _taskRef;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// Not yet acknowledged by the server (offline / in flight).
@override@JsonKey() final  bool pending;
/// A hidden group message (chats/{chatId}/hidden): only these members
/// receive it, the sender included. Empty for normal messages.
 final  List<String> _audience;
/// A hidden group message (chats/{chatId}/hidden): only these members
/// receive it, the sender included. Empty for normal messages.
@override@JsonKey() List<String> get audience {
  if (_audience is EqualUnmodifiableListView) return _audience;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_audience);
}


/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ChatMessageCopyWith<_ChatMessage> get copyWith => __$ChatMessageCopyWithImpl<_ChatMessage>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ChatMessage&&(identical(other.id, id) || other.id == id)&&(identical(other.chatId, chatId) || other.chatId == chatId)&&(identical(other.senderId, senderId) || other.senderId == senderId)&&(identical(other.type, type) || other.type == type)&&(identical(other.subtype, subtype) || other.subtype == subtype)&&(identical(other.text, text) || other.text == text)&&(identical(other.media, media) || other.media == media)&&(identical(other.replyTo, replyTo) || other.replyTo == replyTo)&&(identical(other.forwarded, forwarded) || other.forwarded == forwarded)&&const DeepCollectionEquality().equals(other.location, _location)&&const DeepCollectionEquality().equals(other.contact, _contact)&&(identical(other.poll, poll) || other.poll == poll)&&const DeepCollectionEquality().equals(other.catalogItem, _catalogItem)&&const DeepCollectionEquality().equals(other.order, _order)&&const DeepCollectionEquality().equals(other.meeting, _meeting)&&const DeepCollectionEquality().equals(other.call, _call)&&const DeepCollectionEquality().equals(other.statusReply, _statusReply)&&const DeepCollectionEquality().equals(other.sticker, _sticker)&&const DeepCollectionEquality().equals(other.gif, _gif)&&const DeepCollectionEquality().equals(other.pollTally, _pollTally)&&(identical(other.expiresAt, expiresAt) || other.expiresAt == expiresAt)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.edited, edited) || other.edited == edited)&&(identical(other.deletedForEveryone, deletedForEveryone) || other.deletedForEveryone == deletedForEveryone)&&const DeepCollectionEquality().equals(other.deletedFor, _deletedFor)&&const DeepCollectionEquality().equals(other.deliveredTo, _deliveredTo)&&const DeepCollectionEquality().equals(other.readBy, _readBy)&&const DeepCollectionEquality().equals(other.reactions, _reactions)&&(identical(other.pinnedAt, pinnedAt) || other.pinnedAt == pinnedAt)&&(identical(other.viewOnce, viewOnce) || other.viewOnce == viewOnce)&&(identical(other.suspected, suspected) || other.suspected == suspected)&&const DeepCollectionEquality().equals(other.openedBy, _openedBy)&&const DeepCollectionEquality().equals(other.playedBy, _playedBy)&&(identical(other.albumId, albumId) || other.albumId == albumId)&&const DeepCollectionEquality().equals(other.tasks, _tasks)&&const DeepCollectionEquality().equals(other.reminder, _reminder)&&const DeepCollectionEquality().equals(other.taskDone, _taskDone)&&const DeepCollectionEquality().equals(other.taskRef, _taskRef)&&(identical(other.pending, pending) || other.pending == pending)&&const DeepCollectionEquality().equals(other.audience, _audience));
}


@override
int get hashCode {
    return Object.hashAll([runtimeType,id,chatId,senderId,type,subtype,text,media,replyTo,forwarded,const DeepCollectionEquality().hash(_location),const DeepCollectionEquality().hash(_contact),poll,const DeepCollectionEquality().hash(_catalogItem),const DeepCollectionEquality().hash(_order),const DeepCollectionEquality().hash(_meeting),const DeepCollectionEquality().hash(_call),const DeepCollectionEquality().hash(_statusReply),const DeepCollectionEquality().hash(_sticker),const DeepCollectionEquality().hash(_gif),const DeepCollectionEquality().hash(_pollTally),expiresAt,createdAt,edited,deletedForEveryone,const DeepCollectionEquality().hash(_deletedFor),const DeepCollectionEquality().hash(_deliveredTo),const DeepCollectionEquality().hash(_readBy),const DeepCollectionEquality().hash(_reactions),pinnedAt,viewOnce,suspected,const DeepCollectionEquality().hash(_openedBy),const DeepCollectionEquality().hash(_playedBy),albumId,const DeepCollectionEquality().hash(_tasks),const DeepCollectionEquality().hash(_reminder),const DeepCollectionEquality().hash(_taskDone),const DeepCollectionEquality().hash(_taskRef),pending,const DeepCollectionEquality().hash(_audience)]);
}

@override
String toString() {
    return 'ChatMessage(id: $id, chatId: $chatId, senderId: $senderId, type: $type, subtype: $subtype, text: $text, media: $media, replyTo: $replyTo, forwarded: $forwarded, location: $location, contact: $contact, poll: $poll, catalogItem: $catalogItem, order: $order, meeting: $meeting, call: $call, statusReply: $statusReply, sticker: $sticker, gif: $gif, pollTally: $pollTally, expiresAt: $expiresAt, createdAt: $createdAt, edited: $edited, deletedForEveryone: $deletedForEveryone, deletedFor: $deletedFor, deliveredTo: $deliveredTo, readBy: $readBy, reactions: $reactions, pinnedAt: $pinnedAt, viewOnce: $viewOnce, suspected: $suspected, openedBy: $openedBy, playedBy: $playedBy, albumId: $albumId, tasks: $tasks, reminder: $reminder, taskDone: $taskDone, taskRef: $taskRef, pending: $pending, audience: $audience)';
}


}

/// @nodoc
abstract mixin class _$ChatMessageCopyWith<$Res> implements $ChatMessageCopyWith<$Res> {
  factory _$ChatMessageCopyWith(_ChatMessage value, $Res Function(_ChatMessage) _then) = __$ChatMessageCopyWithImpl;
@override @useResult
$Res call({
 String id, String chatId, String senderId, MessageType type, String? subtype, String? text, MediaInfo? media, ReplyRef? replyTo, bool forwarded, Map<String, dynamic>? location, Map<String, dynamic>? contact, Poll? poll, Map<String, dynamic>? catalogItem, Map<String, dynamic>? order, Map<String, dynamic>? meeting, Map<String, dynamic>? call, Map<String, dynamic>? statusReply, Map<String, dynamic>? sticker, Map<String, dynamic>? gif, Map<String, dynamic>? pollTally, DateTime? expiresAt, DateTime? createdAt, bool edited, bool deletedForEveryone, List<String> deletedFor, Map<String, DateTime> deliveredTo, Map<String, DateTime> readBy, Map<String, String> reactions, DateTime? pinnedAt, bool viewOnce, bool suspected, Map<String, DateTime> openedBy, Map<String, DateTime> playedBy, String? albumId, Map<String, dynamic>? tasks, Map<String, dynamic>? reminder, Map<String, dynamic> taskDone, Map<String, dynamic>? taskRef, bool pending, List<String> audience
});


@override $MediaInfoCopyWith<$Res>? get media;@override $ReplyRefCopyWith<$Res>? get replyTo;@override $PollCopyWith<$Res>? get poll;

}
/// @nodoc
class __$ChatMessageCopyWithImpl<$Res>
    implements _$ChatMessageCopyWith<$Res> {
  __$ChatMessageCopyWithImpl(this._self, this._then);

  final _ChatMessage _self;
  final $Res Function(_ChatMessage) _then;

/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? chatId = null,Object? senderId = null,Object? type = null,Object? subtype = freezed,Object? text = freezed,Object? media = freezed,Object? replyTo = freezed,Object? forwarded = null,Object? location = freezed,Object? contact = freezed,Object? poll = freezed,Object? catalogItem = freezed,Object? order = freezed,Object? meeting = freezed,Object? call = freezed,Object? statusReply = freezed,Object? sticker = freezed,Object? gif = freezed,Object? pollTally = freezed,Object? expiresAt = freezed,Object? createdAt = freezed,Object? edited = null,Object? deletedForEveryone = null,Object? deletedFor = null,Object? deliveredTo = null,Object? readBy = null,Object? reactions = null,Object? pinnedAt = freezed,Object? viewOnce = null,Object? suspected = null,Object? openedBy = null,Object? playedBy = null,Object? albumId = freezed,Object? tasks = freezed,Object? reminder = freezed,Object? taskDone = null,Object? taskRef = freezed,Object? pending = null,Object? audience = null,}) {
  return _then(_ChatMessage(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,chatId: null == chatId ? _self.chatId : chatId // ignore: cast_nullable_to_non_nullable
as String,senderId: null == senderId ? _self.senderId : senderId // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as MessageType,subtype: freezed == subtype ? _self.subtype : subtype // ignore: cast_nullable_to_non_nullable
as String?,text: freezed == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String?,media: freezed == media ? _self.media : media // ignore: cast_nullable_to_non_nullable
as MediaInfo?,replyTo: freezed == replyTo ? _self.replyTo : replyTo // ignore: cast_nullable_to_non_nullable
as ReplyRef?,forwarded: null == forwarded ? _self.forwarded : forwarded // ignore: cast_nullable_to_non_nullable
as bool,location: freezed == location ? _self._location : location // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,contact: freezed == contact ? _self._contact : contact // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,poll: freezed == poll ? _self.poll : poll // ignore: cast_nullable_to_non_nullable
as Poll?,catalogItem: freezed == catalogItem ? _self._catalogItem : catalogItem // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,order: freezed == order ? _self._order : order // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,meeting: freezed == meeting ? _self._meeting : meeting // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,call: freezed == call ? _self._call : call // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,statusReply: freezed == statusReply ? _self._statusReply : statusReply // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,sticker: freezed == sticker ? _self._sticker : sticker // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,gif: freezed == gif ? _self._gif : gif // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,pollTally: freezed == pollTally ? _self._pollTally : pollTally // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,expiresAt: freezed == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,edited: null == edited ? _self.edited : edited // ignore: cast_nullable_to_non_nullable
as bool,deletedForEveryone: null == deletedForEveryone ? _self.deletedForEveryone : deletedForEveryone // ignore: cast_nullable_to_non_nullable
as bool,deletedFor: null == deletedFor ? _self._deletedFor : deletedFor // ignore: cast_nullable_to_non_nullable
as List<String>,deliveredTo: null == deliveredTo ? _self._deliveredTo : deliveredTo // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,readBy: null == readBy ? _self._readBy : readBy // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,reactions: null == reactions ? _self._reactions : reactions // ignore: cast_nullable_to_non_nullable
as Map<String, String>,pinnedAt: freezed == pinnedAt ? _self.pinnedAt : pinnedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,viewOnce: null == viewOnce ? _self.viewOnce : viewOnce // ignore: cast_nullable_to_non_nullable
as bool,suspected: null == suspected ? _self.suspected : suspected // ignore: cast_nullable_to_non_nullable
as bool,openedBy: null == openedBy ? _self._openedBy : openedBy // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,playedBy: null == playedBy ? _self._playedBy : playedBy // ignore: cast_nullable_to_non_nullable
as Map<String, DateTime>,albumId: freezed == albumId ? _self.albumId : albumId // ignore: cast_nullable_to_non_nullable
as String?,tasks: freezed == tasks ? _self._tasks : tasks // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,reminder: freezed == reminder ? _self._reminder : reminder // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,taskDone: null == taskDone ? _self._taskDone : taskDone // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>,taskRef: freezed == taskRef ? _self._taskRef : taskRef // ignore: cast_nullable_to_non_nullable
as Map<String, dynamic>?,pending: null == pending ? _self.pending : pending // ignore: cast_nullable_to_non_nullable
as bool,audience: null == audience ? _self._audience : audience // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}

/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$MediaInfoCopyWith<$Res>? get media {
    if (_self.media == null) {
    return null;
  }

  return $MediaInfoCopyWith<$Res>(_self.media!, (value) {
    return _then(_self.copyWith(media: value));
  });
}/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ReplyRefCopyWith<$Res>? get replyTo {
    if (_self.replyTo == null) {
    return null;
  }

  return $ReplyRefCopyWith<$Res>(_self.replyTo!, (value) {
    return _then(_self.copyWith(replyTo: value));
  });
}/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PollCopyWith<$Res>? get poll {
    if (_self.poll == null) {
    return null;
  }

  return $PollCopyWith<$Res>(_self.poll!, (value) {
    return _then(_self.copyWith(poll: value));
  });
}
}

// dart format on
