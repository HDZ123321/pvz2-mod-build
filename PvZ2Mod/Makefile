TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = PvZ2Mod
PvZ2Mod_FILES = src/PvZ2ModEngine.m src/PvZ2ModUI.m
PvZ2Mod_CFLAGS = -fobjc-arc -O2 -fvisibility=hidden
PvZ2Mod_FRAMEWORKS = Foundation UIKit CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
