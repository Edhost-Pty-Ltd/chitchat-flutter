import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../contacts/data/contacts_repository.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/local_prefs.dart';
import '../data/profile_repository.dart';

/// How to show a person: the name saved in this phone's contacts, else their
/// phone number. The name they registered with is used only when their number
/// is not known (it never replaces the number of an unsaved person).
final displayNameProvider = Provider.family<String, String>((ref, uid) {
  // Anonymous group messages (no name, photo or number).
  if (uid == 'anonymous') return 'Anonymous';
  // Me: what I saved my own number as, else my profile name.
  if (uid.isNotEmpty && uid == ref.watch(currentUidProvider)) {
    ref.watch(contactsProvider); // refreshed with the phone book
    final own = ref.read(sharedPrefsProvider).getString(ContactsRepository.ownNameKey);
    if (own != null && own.trim().isNotEmpty) return own.trim();
    return ref.watch(userProfileProvider(uid)).value?.bestName ?? '';
  }
  final saved = ref.watch(savedNameProvider(uid));
  if (saved != null && saved.isNotEmpty) return saved;
  final profile = ref.watch(userProfileProvider(uid)).value;
  final phone = profile?.phoneNumber;
  if (phone != null && phone.isNotEmpty) return prettyPhone(phone);
  return profile?.bestName ?? '';
});
