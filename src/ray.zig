const Ray = @This();

const Iterator = struct {
    ray: Ray,
    pos: i32,
    stop: i32,

    pub fn next(self: *Iterator) ?i32 {
        if (self.pos == self.stop) {
            return null;
        }
        defer self.pos -= 1;
        return self.pos;
    }
};

length: i32,
speed: i32,
position: i32 = 0,
distance: i32 = 60,
vposition: i32 = 0,
force: bool,

pub fn init(length: i32, speed: i32, distance: i32, position: i32, force: bool) Ray {
    const ray = Ray{
        .length = length,
        .speed = speed,
        .position = position,
        .distance = distance,
        .vposition = 0,
        .force = force,
    };

    return ray;
}

pub fn tick(self: *Ray) void {
    self.vposition += self.speed;
    if (self.vposition >= self.distance) {
        self.position += 1;
        self.vposition -= self.distance;
    }
}

pub fn atPos(self: Ray, pos: i32) i32 {
    if (pos > self.position) {
        return 0;
    }

    if (pos < self.position - self.length) {
        return 0;
    }

    const heat = @divTrunc(100 * (pos - self.position + self.length), self.length);

    return heat;
}

pub fn iterator(self: Ray) Iterator {
    return .{ .ray = self, .pos = self.position, .stop = self.position - self.length - 2 };
}
