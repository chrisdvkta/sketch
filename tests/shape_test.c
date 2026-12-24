#include "../Sources/ShapeRecognizer.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static const char *names[] = {"none", "line", "arrow", "rectangle", "ellipse", "diamond"};
static int failures;
static double noise(double a) { return a * (2.0 * rand() / RAND_MAX - 1); }

// Walk a polyline as a shaky finger would: slow drift plus jitter.
static void check(const char *label, SKShapeKind want, const SKPoint *v, size_t n, double wobble) {
    int hits = 0, runs = 200, got[6] = {0};
    for (int r = 0; r < runs; r++) {
        SKPoint out[4000]; size_t m = 0;
        double ph = noise(3), phy = noise(3);
        for (size_t i = 1; i < n; i++) {
            double d = hypot(v[i].x - v[i-1].x, v[i].y - v[i-1].y);
            int steps = (int)(d / 6) + 1;
            for (int s = 0; s < steps; s++) {
                double t = (double)s / steps;
                out[m] = (SKPoint){v[i-1].x + t*(v[i].x - v[i-1].x) + wobble*sin(m*.09+ph) + noise(wobble*.3),
                                   v[i-1].y + t*(v[i].y - v[i-1].y) + wobble*cos(m*.07+phy) + noise(wobble*.3)};
                m++;
            }
        }
        SKShapeKind k = SKRecognizeShape(out, m, 24).kind;
        got[k]++; hits += k == want;
    }
    int ok = hits >= runs * 0.95;
    failures += !ok;
    printf("%s %-22s want %-9s %d/%d", ok ? "ok  " : "FAIL", label, names[want], hits, runs);
    if (!ok) for (int i = 0; i < 6; i++) if (got[i]) printf(" %s=%d", names[i], got[i]);
    puts("");
}
#define CHECK(label, want, wobble, ...) do { SKPoint v[] = {__VA_ARGS__}; \
    check(label, want, v, sizeof v / sizeof *v, wobble); } while (0)

int main(void) {
    CHECK("line", SKShapeLine, 4, {0,0},{300,120});
    CHECK("short line", SKShapeLine, 1.5, {0,0},{60,0});
    CHECK("box", SKShapeRectangle, 4, {0,0},{260,0},{260,140},{0,140},{4,8});
    CHECK("box, gap at corner", SKShapeRectangle, 4, {0,0},{200,5},{205,200},{-4,195},{0,22});
    CHECK("wide box", SKShapeRectangle, 3, {0,0},{400,0},{400,80},{0,80},{0,0});
    CHECK("small box", SKShapeRectangle, 2, {0,0},{60,0},{60,45},{0,45},{0,0});
    CHECK("box, reversed", SKShapeRectangle, 4, {260,140},{260,0},{0,0},{0,140},{255,138});
    CHECK("diamond", SKShapeDiamond, 4, {100,0},{200,90},{100,180},{0,90},{98,3});
    CHECK("arrow", SKShapeArrow, 3, {0,0},{250,40},{205,5},{250,40},{195,65});
    CHECK("arrow, crossed head", SKShapeArrow, 3, {0,0},{0,250},{-35,205},{35,205},{0,250});
    CHECK("arrow, long shaft", SKShapeArrow, 3, {0,0},{500,0},{460,-34},{500,0},{460,34});
    CHECK("L shape", SKShapeNone, 3, {0,0},{0,200},{150,200});
    CHECK("zigzag", SKShapeNone, 3, {0,0},{50,100},{100,0},{150,100},{200,0});
    CHECK("tick", SKShapeNone, 2, {0,0},{30,40},{110,-70});
    CHECK("triangle", SKShapeNone, 3, {100,0},{200,180},{0,180},{100,0});
    CHECK("dot", SKShapeNone, 0.5, {0,0},{5,5});
    SKPoint c[61], h[31], sp[181];
    for (int i = 0; i <= 60; i++) c[i] = (SKPoint){90*cos(i*M_PI/30), 90*sin(i*M_PI/30)};
    check("circle", SKShapeEllipse, c, 61, 4);
    for (int i = 0; i <= 60; i++) c[i].x *= 1.9;
    check("ellipse", SKShapeEllipse, c, 61, 4);
    for (int i = 0; i <= 30; i++) h[i] = (SKPoint){90*cos(i*M_PI/30), 90*sin(i*M_PI/30)};
    check("half circle", SKShapeNone, h, 31, 3);
    for (int i = 0; i <= 180; i++) sp[i] = (SKPoint){i*.6*cos(i*M_PI/30), i*.6*sin(i*M_PI/30)};
    check("spiral", SKShapeNone, sp, 181, 2);
    printf("%d failing\n", failures);
    return failures != 0;
}
