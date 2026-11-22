TARGET := iphone:clang:latest:12.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = layoutprobe

layoutprobe_FILES = probe.m
layoutprobe_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
layoutprobe_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
