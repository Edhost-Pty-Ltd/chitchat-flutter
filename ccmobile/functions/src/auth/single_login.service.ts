// ─── Single Login Enforcement ────────────────────────────────────────────────
// Enforces one active session per phone number across both app flavors.
// When a user logs into a new device/app with the same phone number, all
// previous sessions are automatically terminated.
//
// Firestore trigger: users/{userId}/devices/{deviceId}
// When a device document is written with a phoneNumber field, this function:
// 1. Finds all other devices with the same phoneNumber (across all users)
// 2. Sets forceLogout=true on those devices
// 3. The client's ForceLogoutService detects this and logs out immediately
//
// The newest login always wins. No dialogs, no asking permission.

import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { FieldValue } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { FIRESTORE_DATABASE_ID, REGION } from '../config/environment';
import { log, maskPhone } from '../utils/logger';

interface DeviceData {
  phoneNumber?: string;
  app?: 'messenger' | 'business';
  platform?: string;
  model?: string;
  updatedAt?: FirebaseFirestore.Timestamp;
  forceLogout?: boolean;
}

export const enforceSingleLogin = onDocumentWritten(
  {
    // The app's data lives in the named database, not (default).
    database: FIRESTORE_DATABASE_ID,
    document: 'users/{userId}/devices/{deviceId}',
    region: REGION,
    maxInstances: 50,
  },
  async (event) => {
    const userId = event.params.userId;
    const deviceId = event.params.deviceId;
    
    // A new sign-in only: the row is created at sign-in (and deleted at
    // sign-out). Apps re-save their row on every launch; those updates must
    // not log the other phone out.
    // A row that was flagged and is now cleared is also a new sign-in: the
    // app signed in again on this device and cleared its leftover flag.
    const before = event.data?.before.exists ? (event.data.before.data() as DeviceData) : null;
    const after = event.data?.after.exists ? (event.data.after.data() as DeviceData) : null;
    const signedInAgain = before?.forceLogout === true && after != null && after.forceLogout !== true;
    if (!after || (before && !signedInAgain)) {
      return;
    }

    const newDeviceData = after;
    const phoneNumber = newDeviceData.phoneNumber;

    // Skip if no phone number (companion devices, etc.)
    if (!phoneNumber) {
      return;
    }

    // Skip if this device is already being forced to logout
    if (newDeviceData.forceLogout === true) {
      return;
    }

    const appName = newDeviceData.app === 'messenger' ? 'ChitChat Messenger' : 'ChitChat Business';
    const deviceInfo = newDeviceData.model || 'another device';

    try {
      // One phone number is one account (users/{uid}), so its other
      // sessions are this account's other device rows.
      const devicesSnapshot = await db.collection('users').doc(userId).collection('devices').get();
      const duplicates: Array<{ uid: string; devId: string; app: string }> = [];
      for (const deviceDoc of devicesSnapshot.docs) {
        const data = deviceDoc.data() as DeviceData;
        if (deviceDoc.id === deviceId || data.forceLogout === true) continue;
        duplicates.push({
          uid: userId,
          devId: deviceDoc.id,
          app: data.app === 'messenger' ? 'ChitChat Messenger' : 'ChitChat Business',
        });
      }

      if (duplicates.length === 0) {
        return;
      }

      log.info('Enforcing single login', {
        phoneNumber: maskPhone(phoneNumber),
        newDevice: { userId, deviceId, app: appName },
        terminatingSessions: duplicates.length,
      });

      // Set forceLogout flag on all duplicate devices using batch writes
      const batchSize = 500; // Firestore batch limit
      for (let i = 0; i < duplicates.length; i += batchSize) {
        const batch = db.batch();
        const chunk = duplicates.slice(i, i + batchSize);

        for (const dup of chunk) {
          const ref = db
            .collection('users')
            .doc(dup.uid)
            .collection('devices')
            .doc(dup.devId);

          batch.update(ref, {
            forceLogout: true,
            logoutReason: `Logged in on ${appName}`,
            loggedInOn: `${appName} (${deviceInfo})`,
            loggedOutAt: FieldValue.serverTimestamp(),
          });
        }

        await batch.commit();
      }

      log.info('Single login enforced', {
        phoneNumber: maskPhone(phoneNumber),
        sessionsTerminated: duplicates.length,
      });

    } catch (error) {
      log.error('Error enforcing single login', {
        userId,
        deviceId,
        phoneNumber: maskPhone(phoneNumber),
        error: String(error),
      });
      // Don't throw - we don't want to fail device registration if this fails
    }
  }
);
