TARGET := iphone:clang:latest:15.0
ARCHS := arm64
THEOS_PACKAGE_SCHEME := rootless
INSTALL_TARGET_PROCESSES := Sketch
FINALPACKAGE ?= 1
export THEOS ?= $(HOME)/theos

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME := Sketch
Sketch_FILES := $(wildcard Sources/*.m) $(wildcard Sources/*.c)
Sketch_FRAMEWORKS := UIKit PencilKit QuartzCore CoreGraphics
Sketch_CFLAGS := -fobjc-arc -O2 -Wall
Sketch_CODESIGN_FLAGS := -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk

.PHONY: check
check:
	@mkdir -p .theos
	@cc -O2 -Wall -Wextra tests/shape_test.c Sources/ShapeRecognizer.c -lm -o .theos/shape_test && .theos/shape_test
