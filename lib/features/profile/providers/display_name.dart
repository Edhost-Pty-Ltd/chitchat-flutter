import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../contacts/data/contacts_repository.dart';
import '../data/profile_repository.dart';

/// How to show a person: the name saved in my phone book, else their profile
/// name, else their phone number (RN: callerIdentityFor / notificationName).
final displayNameProvider = Provider.family<String, String>((ref, uid) {
  final saved = ref.watch(savedNameProvider(uid));
  if (saved != null && saved.isNotEmpty) return saved;
  final profile = ref.watch(userProfileProvider(uid)).value;
  return profile?.bestName ?? '';
});
