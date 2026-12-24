// Pure geometry: rough stroke in, clean outline out. No Apple frameworks, so it is testable on Linux.
#pragma once
#include <stddef.h>

typedef struct { double x, y; } SKPoint;

typedef enum {
    SKShapeNone, SKShapeLine, SKShapeArrow, SKShapeRectangle, SKShapeEllipse, SKShapeDiamond
} SKShapeKind;

#define SK_MAX_VERTICES 80

typedef struct {
    SKShapeKind kind;
    size_t count;                       // vertices of the clean outline, in drawing order
    SKPoint vertices[SK_MAX_VERTICES];  // closed shapes repeat the first vertex at the end
} SKShape;

/// `minimumSize` is the smallest stroke extent (in canvas points) worth converting.
SKShape SKRecognizeShape(const SKPoint *points, size_t count, double minimumSize);
