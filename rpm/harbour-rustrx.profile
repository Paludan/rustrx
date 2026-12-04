# -*- mode: sh -*-
# Rustrx's own sandbox lines: sailjail adds this file for the app by its
# name (harbour-rustrx.desktop). The app lock asks the phone's own unlock,
# the security code or a fingerprint, through the device lock service
# (src/AppLock.h), the two lines sailfish-browser.profile has for its
# saved passwords. Nothing else.
dbus-system.talk org.nemomobile.devicelock
dbus-system.call org.nemomobile.devicelock=org.nemomobile.devicelock.Authenticator.*@/authenticator
