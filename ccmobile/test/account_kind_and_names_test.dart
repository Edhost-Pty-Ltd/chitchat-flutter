import 'package:chitchat/features/contacts/data/contacts_repository.dart';
import 'package:chitchat/features/profile/domain/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('account kind follows the app in use', () {
    test('business account signed in to Messenger is personal', () {
      final p = UserProfile.fromMap('u', {'accountType': 'business', 'activeApp': 'messenger'});
      expect(p.isBusiness, isFalse);
    });
    test('business account on Business stays business', () {
      final p = UserProfile.fromMap('u', {'accountType': 'business', 'activeApp': 'business'});
      expect(p.isBusiness, isTrue);
    });
    test('older documents without activeApp keep their kind', () {
      expect(UserProfile.fromMap('u', {'accountType': 'business'}).isBusiness, isTrue);
    });
  });

  group('saved names', () {
    test("this phone's name wins over the account's other phones", () {
      const snap = ContactsSnapshot(
        permission: ContactsPermission.granted,
        contacts: [AppContact(name: 'Mom', phone: '+27820000001', uid: 'a')],
        accountContacts: [
          AppContact(name: 'Mother', phone: '+27820000001', uid: 'a'),
          AppContact(name: 'Mr E', phone: '+27820000009', uid: 'e'),
        ],
      );
      expect(snap.namesByUid['a'], 'Mom');
      expect(snap.namesByUid['e'], 'Mr E');
      expect(snap.namesByPhone['+27820000009'], 'Mr E');
      // The account's names are not added to this phone's contact list.
      expect(snap.contacts, hasLength(1));
    });
  });
}
