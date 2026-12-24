#!/bin/bash

set -e

echo "======================================"
echo "   CHITCHAT DEPENDENCY INSTALLER"
echo "======================================"

if ! command -v flutter >/dev/null 2>&1; then
  echo "ERROR: Flutter is not installed or not in PATH."
  exit 1
fi

if [ ! -f pubspec.yaml ]; then
  echo "ERROR: Run this script from your Flutter project root."
  exit 1
fi

echo "Installing production dependencies..."

flutter pub add \
  flutter_riverpod riverpod_annotation go_router \
  freezed_annotation json_annotation \
  dio logger uuid intl collection \
  firebase_core firebase_auth cloud_firestore \
  firebase_storage firebase_messaging firebase_database \
  firebase_crashlytics firebase_analytics firebase_app_check \
  firebase_performance firebase_remote_config \
  image_picker file_picker cached_network_image \
  flutter_image_compress video_player photo_view \
  path_provider mime share_plus url_launcher \
  record just_audio audio_waveforms \
  livekit_client flutter_callkit_incoming \
  flutter_contacts permission_handler connectivity_plus \
  flutter_secure_storage shared_preferences \
  drift drift_flutter sqlite3_flutter_libs \
  device_info_plus package_info_plus \
  flutter_local_notifications

echo "Installing development dependencies..."

flutter pub add --dev \
  build_runner riverpod_generator riverpod_lint \
  custom_lint freezed json_serializable drift_dev \
  mocktail fake_cloud_firestore firebase_auth_mocks \
  network_image_mock

echo "Resolving dependencies..."

flutter pub get

echo "======================================"
echo "   INSTALLATION COMPLETED"
echo "======================================"

echo "Next: Configure Firebase and generate code."
