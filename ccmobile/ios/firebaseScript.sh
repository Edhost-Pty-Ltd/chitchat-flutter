if [ "$CONFIGURATION" == "Debug-messenger" ] || [ "$CONFIGURATION" == "Release-messenger" ]; then
  cp Runner/messenger/GoogleService-Info.plist Runner/GoogleService-Info.plist
elif [ "$CONFIGURATION" == "Debug-business" ] || [ "$CONFIGURATION" == "Release-business" ]; then
  cp Runner/business/GoogleService-Info.plist Runner/GoogleService-Info.plist
fi

