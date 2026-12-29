import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../core/utils/firestore_parsing.dart';
import '../../personalisation/domain/profile_look.dart';

part 'user_profile.freezed.dart';

/// Everyone / My contacts / Nobody (RN `PrivacyLevel`).
enum PrivacyLevel {
  everyone('Everyone'),
  contacts('Contacts'),
  nobody('Nobody');

  const PrivacyLevel(this.wire);
  final String wire;
  String get label => switch (this) { everyone => 'Everyone', contacts => 'My contacts', nobody => 'Nobody' };
  static PrivacyLevel parse(Object? v, [PrivacyLevel fallback = PrivacyLevel.contacts]) =>
      PrivacyLevel.values.firstWhere((e) => e.wire == v, orElse: () => fallback);
}

@freezed
abstract class Address with _$Address {
  const Address._();
  const factory Address({
    @Default('') String street,
    @Default('') String city,
    @Default('') String province,
    @Default('') String postalCode,
    @Default('') String country,
  }) = _Address;

  factory Address.fromMap(Map<String, dynamic> m) => Address(
        street: m['street'] as String? ?? '',
        city: m['city'] as String? ?? '',
        province: m['province'] as String? ?? '',
        postalCode: m['postalCode'] as String? ?? '',
        country: m['country'] as String? ?? '',
      );

  Map<String, dynamic> toMap() =>
      {'street': street, 'city': city, 'province': province, 'postalCode': postalCode, 'country': country};

  bool get isEmpty => [street, city, province, postalCode, country].every((e) => e.trim().isEmpty);
  String get oneLine => [street, city, province, postalCode, country].where((e) => e.trim().isNotEmpty).join(', ');
}

/// Opening hours for one day: "9:00 AM" - "5:00 PM", or "Closed".
@freezed
abstract class DayHours with _$DayHours {
  const DayHours._();
  const factory DayHours({required String open, required String close}) = _DayHours;
  bool get closed => open == 'Closed';
  static const closedDay = DayHours(open: 'Closed', close: 'Closed');
}

const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

@freezed
abstract class BusinessInfo with _$BusinessInfo {
  const BusinessInfo._();
  const factory BusinessInfo({
    String? name,
    String? email,
    String? website,
    String? industry,
    Address? address,
    @Default('Africa/Johannesburg') String timezone,
    Map<String, DayHours>? workSchedule,
    @Default(false) bool autoReplyEnabled,
    @Default('') String autoReplyMessage,
  }) = _BusinessInfo;

  factory BusinessInfo.fromMap(Map<String, dynamic> m) {
    final schedule = readMap(m['workSchedule']);
    final responder = readMap(m['autoResponder']);
    return BusinessInfo(
      name: readString(m['name']),
      email: readString(m['email']),
      website: readString(m['website']),
      industry: readString(m['industry']),
      address: m['address'] is Map ? Address.fromMap(readMap(m['address'])) : null,
      timezone: readString(m['timezone']) ?? 'Africa/Johannesburg',
      workSchedule: schedule.isEmpty
          ? null
          : {
              for (final e in schedule.entries)
                e.key: DayHours(open: readMap(e.value)['open'] as String? ?? 'Closed', close: readMap(e.value)['close'] as String? ?? 'Closed'),
            },
      autoReplyEnabled: readBool(responder['enabled']),
      autoReplyMessage: responder['message'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'email': email,
        'website': website,
        'industry': industry,
        'address': address?.toMap(),
        'timezone': timezone,
        'workSchedule': workSchedule == null
            ? null
            : {for (final e in workSchedule!.entries) e.key: {'open': e.value.open, 'close': e.value.close}},
        'autoResponder': {'enabled': autoReplyEnabled, 'message': autoReplyMessage},
      };
}

/// The privacy subset other people need (mirrored on the profile doc).
@freezed
abstract class PublicPrivacy with _$PublicPrivacy {
  const factory PublicPrivacy({
    @Default(PrivacyLevel.contacts) PrivacyLevel lastSeen,
    @Default(PrivacyLevel.contacts) PrivacyLevel profilePhoto,
    @Default(PrivacyLevel.everyone) PrivacyLevel about,
    @Default(PrivacyLevel.contacts) PrivacyLevel groups,
    @Default(PrivacyLevel.everyone) PrivacyLevel calls,
    @Default(true) bool readReceipts,
  }) = _PublicPrivacy;

  factory PublicPrivacy.fromMap(Map<String, dynamic> m) => PublicPrivacy(
        lastSeen: PrivacyLevel.parse(m['lastSeen']),
        profilePhoto: PrivacyLevel.parse(m['profilePhoto']),
        about: PrivacyLevel.parse(m['about'], PrivacyLevel.everyone),
        groups: PrivacyLevel.parse(m['groups']),
        calls: PrivacyLevel.parse(m['calls'], PrivacyLevel.everyone),
        readReceipts: readBool(m['readReceipts'], true),
      );
}

@freezed
abstract class UserProfile with _$UserProfile {
  const UserProfile._();
  const factory UserProfile({
    required String uid,
    String? phoneNumber,
    @Default('') String displayName,
    String? firstName,
    String? lastName,
    String? about,
    String? photoPath,
    @Default('personal') String accountType,
    BusinessInfo? business,
    @Default(PublicPrivacy()) PublicPrivacy privacy,
    @Default(true) bool identityVerified,
    /// Verified business tick. Set by ChitChat staff only (never by the account).
    @Default(false) bool verifiedBusiness,
    /// Profile effect, header theme and animated photo (personalisation).
    @Default(ProfileLook.none) ProfileLook look,
    DateTime? createdAt,
  }) = _UserProfile;

  factory UserProfile.fromMap(String uid, Map<String, dynamic> m) => UserProfile(
        uid: uid,
        phoneNumber: readString(m['phoneNumber']),
        displayName: m['displayName'] as String? ?? '',
        firstName: readString(m['firstName']),
        lastName: readString(m['lastName']),
        about: readString(m['about']),
        photoPath: readString(m['photoPath']),
        accountType: _kindOf(m),
        business: m['business'] is Map ? BusinessInfo.fromMap(readMap(m['business'])) : null,
        privacy: PublicPrivacy.fromMap(readMap(m['privacyPublic'])),
        identityVerified: readBool(m['identityVerified'], true),
        verifiedBusiness: m['verifiedBusiness'] == true,
        look: ProfileLook.fromMap(m['look']),
        createdAt: readTime(m['createdAt']),
      );

  bool get isBusiness => accountType == 'business';

  /// A business account signed in to ChitChat Messenger is a personal one
  /// until it signs in to Business again (activeApp is the app in use now).
  static String _kindOf(Map<String, dynamic> m) {
    final kind = readString(m['accountType']) ?? 'personal';
    if (kind == 'business' && readString(m['activeApp']) == 'messenger') return 'personal';
    return kind;
  }

  /// Never show a uid as a name; fall back to the phone number (RN notificationName).
  String get bestName => displayName.trim().isNotEmpty ? displayName.trim() : (phoneNumber ?? 'Unknown');
}
