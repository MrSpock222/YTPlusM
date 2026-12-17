TARGET = iphone:clang:latest:14.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = YouTube
FINALPACKAGE = 1
DEBUG = 0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YTPlusExtras
$(TWEAK_NAME)_FILES = Tweak.x Settings.x Gestures.x
$(TWEAK_NAME)_FRAMEWORKS = UIKit CoreGraphics MediaPlayer AVFoundation
$(TWEAK_NAME)_CFLAGS = -fobjc-arc $(EXTRA_CFLAGS)

include $(THEOS_MAKE_PATH)/tweak.mk
