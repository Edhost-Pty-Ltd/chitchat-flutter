#!/bin/bash

# This script adds the Firebase Crashlytics dSYM upload script to your Xcode project
# Run this once, then rebuild your app

echo "Adding Firebase Crashlytics upload script to Xcode project..."

# Path to your project
PROJECT_DIR="ios"
PROJECT_FILE="$PROJECT_DIR/Runner.xcodeproj/project.pbxproj"

# Check if project file exists
if [ ! -f "$PROJECT_FILE" ]; then
    echo "Error: Could not find $PROJECT_FILE"
    exit 1
fi

# Check if the script already exists
if grep -q "FirebaseCrashlytics/run" "$PROJECT_FILE"; then
    echo "⚠️  Crashlytics upload script already exists in the project"
    exit 0
fi

echo "
📝 Manual Steps Required:

1. Open Xcode: open ios/Runner.xcodeproj
2. Select the 'Runner' project in the left sidebar
3. Select the 'Runner' target
4. Go to 'Build Phases' tab
5. Click '+' at the top left and select 'New Run Script Phase'
6. Drag this new 'Run Script' phase to be AFTER 'Compile Sources' and BEFORE 'Embed Frameworks'
7. Name it: 'Upload Crashlytics dSYMs'
8. Paste this script:

\"\${PODS_ROOT}/FirebaseCrashlytics/run\"

9. Add Input Files (click '+' under 'Input Files'):

\${DWARF_DSYM_FOLDER_PATH}/\${DWARF_DSYM_FILE_NAME}/Contents/Resources/DWARF/\${TARGET_NAME}

10. Add Output Files (click '+' under 'Output Files'):

\${DERIVED_FILE_DIR}/Crashlytics/\${TARGET_NAME}-dSYM.uploaded

11. Save and rebuild

This script will automatically upload dSYM files to Firebase Crashlytics after each build.
"
