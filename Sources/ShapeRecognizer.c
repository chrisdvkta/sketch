#include "ShapeRecognizer.h"
#include <math.h>

#define SAMPLES 96
#define PI 3.14159265358979323846

static double dist(SKPoint a, SKPoint b) { return hypot(a.x - b.x, a.y - b.y); }

static double segmentDistance(SKPoint p, SKPoint a, SKPoint b) {
    double dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy;
    double t = len2 > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2 : 0;
    t = fmax(0, fmin(1, t));
    return dist(p, (SKPoint){a.x + t * dx, a.y + t * dy});
}

static double pathLength(const SKPoint *p, size_t n) {
    double total = 0;
    for (size_t i = 1; i < n; i++) total += dist(p[i - 1], p[i]);
    return total;
}

static void resample(const SKPoint *in, size_t n, double length, SKPoint out[SAMPLES]) {
    double step = length / (SAMPLES - 1), travelled = 0;
    size_t made = 0;
    out[made++] = in[0];
    for (size_t i = 1; i < n && made < SAMPLES; i++) {
        double d = dist(in[i - 1], in[i]);
        while (d > 0 && made < SAMPLES && travelled + d >= step * made) {
            double t = (step * made - travelled) / d;
            out[made++] = (SKPoint){in[i - 1].x + t * (in[i].x - in[i - 1].x),
                                    in[i - 1].y + t * (in[i].y - in[i - 1].y)};
        }
        travelled += d;
    }
    while (made < SAMPLES) out[made++] = in[n - 1];
}

static double meanDistance(const SKPoint *from, size_t n, const SKPoint *line, size_t m) {
    double total = 0;
    for (size_t i = 0; i < n; i++) {
        double best = INFINITY;
        for (size_t j = 1; j < m; j++) best = fmin(best, segmentDistance(from[i], line[j - 1], line[j]));
        total += best;
    }
    return total / n;
}

// Largest distance from the chord, relative to the chord's length.
static double bend(const SKPoint *p, size_t n) {
    double chord = dist(p[0], p[n - 1]), worst = 0;
    if (chord <= 0) return INFINITY;
    for (size_t i = 0; i < n; i++) worst = fmax(worst, segmentDistance(p[i], p[0], p[n - 1]));
    return worst / chord;
}

// Level out lines within about 5 degrees of horizontal or vertical.
static SKPoint straighten(SKPoint a, SKPoint b) {
    double dx = fabs(b.x - a.x), dy = fabs(b.y - a.y);
    if (dy < dx * 0.09) b.y = a.y;
    else if (dx < dy * 0.09) b.x = a.x;
    return b;
}

static int recognizeArrow(const SKPoint *p, SKShape *shape) {
    // The tip is the point farthest from the start; the head doubles back from it.
    // Drawing the head can touch the tip twice, so take the first peak, not the overall farthest point.
    double farthest = 0;
    for (size_t i = 1; i < SAMPLES; i++) farthest = fmax(farthest, dist(p[0], p[i]));
    size_t tip = 0;
    double shaft = 0;
    for (size_t i = 1; i < SAMPLES; i++) {
        double d = dist(p[0], p[i]);
        if (d > shaft) { shaft = d; tip = i; }
        else if (shaft > farthest * 0.85 && d < shaft - farthest * 0.03) break;
    }
    if (tip < 8 || tip > SAMPLES - 5) return 0;
    if (bend(p, tip + 1) > 0.08 || pathLength(p, tip + 1) > shaft * 1.12) return 0;

    double ux = (p[tip].x - p[0].x) / shaft, uy = (p[tip].y - p[0].y) / shaft;
    double left = 0, right = 0, reach = 0;
    for (size_t i = tip + 1; i < SAMPLES; i++) {
        double dx = p[i].x - p[tip].x, dy = p[i].y - p[tip].y;
        double side = ux * dy - uy * dx;
        left = fmax(left, side);
        right = fmax(right, -side);
        reach = fmax(reach, hypot(dx, dy));
    }
    if (left < shaft * 0.05 || right < shaft * 0.05 || reach > shaft * 0.65) return 0;

    SKPoint a = p[0], b = straighten(p[0], p[tip]);
    double angle = atan2(b.y - a.y, b.x - a.x);
    double head = fmax(shaft * 0.12, fmin(shaft * 0.4, reach));
    SKPoint one = {b.x - head * cos(angle - PI / 6), b.y - head * sin(angle - PI / 6)};
    SKPoint two = {b.x - head * cos(angle + PI / 6), b.y - head * sin(angle + PI / 6)};
    *shape = (SKShape){SKShapeArrow, 5, {a, b, one, b, two}};
    return 1;
}

static SKShape closedCandidate(SKShapeKind kind, double cx, double cy, double rx, double ry) {
    SKShape s = {kind, 0, {{0, 0}}};
    if (kind == SKShapeEllipse) {
        for (int i = 0; i <= 72; i++) {
            double t = 2 * PI * i / 72 - PI / 2;
            s.vertices[s.count++] = (SKPoint){cx + rx * cos(t), cy + ry * sin(t)};
        }
        return s;
    }
    static const double corners[2][5][2] = {
        {{-1, -1}, {1, -1}, {1, 1}, {-1, 1}, {-1, -1}},
        {{0, -1}, {1, 0}, {0, 1}, {-1, 0}, {0, -1}},
    };
    const double (*c)[2] = corners[kind == SKShapeDiamond];
    for (int i = 0; i < 5; i++) s.vertices[s.count++] = (SKPoint){cx + rx * c[i][0], cy + ry * c[i][1]};
    return s;
}

static int recognizeClosed(const SKPoint *p, double length, SKShape *shape) {
    if (dist(p[0], p[SAMPLES - 1]) > length * 0.14) return 0;

    double minX = INFINITY, minY = INFINITY, maxX = -INFINITY, maxY = -INFINITY;
    for (size_t i = 0; i < SAMPLES; i++) {
        minX = fmin(minX, p[i].x); maxX = fmax(maxX, p[i].x);
        minY = fmin(minY, p[i].y); maxY = fmax(maxY, p[i].y);
    }
    double rx = (maxX - minX) / 2, ry = (maxY - minY) / 2;
    double cx = (minX + maxX) / 2, cy = (minY + maxY) / 2;
    if (fmin(rx, ry) < fmax(rx, ry) * 0.12) return 0;
    if (length > 4 * (rx + ry) * 1.25) return 0;  // scribbles travel much farther than an outline

    static const SKShapeKind kinds[] = {SKShapeRectangle, SKShapeEllipse, SKShapeDiamond};
    double best = INFINITY;
    SKShapeKind kind = SKShapeNone;
    for (int k = 0; k < 3; k++) {
        SKShape candidate = closedCandidate(kinds[k], cx, cy, rx, ry);
        SKPoint outline[SAMPLES];
        resample(candidate.vertices, candidate.count, pathLength(candidate.vertices, candidate.count), outline);
        // Both directions: the stroke follows the outline, and the outline is fully covered.
        double error = fmax(meanDistance(p, SAMPLES, candidate.vertices, candidate.count),
                            meanDistance(outline, SAMPLES, p, SAMPLES)) / fmin(rx, ry);
        if (error < best) { best = error; kind = kinds[k]; }
    }
    if (best > 0.13) return 0;

    // Nearly square or round becomes exactly so.
    if (fabs(rx - ry) < fmax(rx, ry) * 0.12) rx = ry = (rx + ry) / 2;
    *shape = closedCandidate(kind, cx, cy, rx, ry);
    return 1;
}

SKShape SKRecognizeShape(const SKPoint *points, size_t count, double minimumSize) {
    SKShape shape = {SKShapeNone, 0, {{0, 0}}};
    if (count < 2) return shape;
    double length = pathLength(points, count);
    if (!(length >= minimumSize) || length <= 0) return shape;

    SKPoint p[SAMPLES];
    resample(points, count, length, p);

    double chord = dist(p[0], p[SAMPLES - 1]);
    if (chord > length * 0.92 && bend(p, SAMPLES) < 0.06) {
        shape = (SKShape){SKShapeLine, 2, {p[0], straighten(p[0], p[SAMPLES - 1])}};
        return shape;
    }
    if (recognizeArrow(p, &shape) || recognizeClosed(p, length, &shape)) return shape;
    return shape;
}
