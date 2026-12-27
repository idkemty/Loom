#![forbid(unsafe_code)]
//! Draws the same scenes with two copies of loom-raster-3d in turns.
//! raster-pair check COUNT     random scenes, every byte compared, 1 and 6 lanes
//! raster-pair time ROUNDS     milliseconds, median of the rounds

use std::time::Instant;

struct Random(u32);
impl Random {
    fn word(&mut self) -> u32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0
    }
    fn next(&mut self) -> f32 {
        (self.word() >> 8) as f32 / 16_777_216.
    }
    fn signed(&mut self, reach: f32) -> f32 {
        (self.next() * 2. - 1.) * reach
    }
    fn some(&mut self, share: f32) -> bool {
        self.next() < share
    }
    fn tint(&mut self) -> [f32; 3] {
        [self.next(), self.next(), self.next()]
    }
    fn point(&mut self, reach: f32) -> [f32; 3] {
        [self.signed(reach), self.signed(reach), self.signed(reach)]
    }
}

macro_rules! copy {
    ($name:ident, $raster:ident) => {
        mod $name {
            use super::Random;
            use $raster::math::{cross, dot, sub, unit};
            use $raster::*;
            use std::sync::Arc;

            fn camera(eye: [f32; 3], aspect: f32) -> (Matrix, [f32; 3], [f32; 3]) {
                let back = unit(eye);
                let right = unit(cross([0., 1., 0.], back));
                let up = cross(back, right);
                let (near, far, f) = (0.1, 60., 1.732);
                let row = |a: [f32; 3], s: f32| [a[0] * s, a[1] * s, a[2] * s, -dot(a, eye) * s];
                let (x, y) = (row(right, f / aspect), row(up, f));
                let z = row(back, 1.);
                let k = far / (near - far);
                let depth = [z[0] * k, z[1] * k, z[2] * k, z[3] * k + near * k];
                let w = z.map(|v| -v);
                (std::array::from_fn(|c| [x[c], y[c], depth[c], w[c]]), right, up)
            }

            fn shadow(towards: [f32; 3], reach: f32) -> ShadowProjection {
                let right = unit(cross([0.01, 1., 0.02], towards));
                let up = cross(towards, right);
                let s = 1. / reach;
                let row = |a: [f32; 3], s: f32, d: f32| [a[0] * s, a[1] * s, a[2] * s, d];
                let (x, y, z) = (row(right, s, 0.), row(up, s, 0.), row(towards, -0.5 * s, 0.5));
                let w = [0., 0., 0., 1.];
                ShadowProjection {
                    matrix: std::array::from_fn(|c| [x[c], y[c], z[c], w[c]]),
                    texel: 2. * reach / 1024.,
                    bias: 0.002,
                }
            }

            fn ball(segments: u32, rings: u32) -> Mesh {
                let mut vertices = Vec::new();
                for r in 0..=rings {
                    for s in 0..=segments {
                        let (v, u) = (r as f32 / rings as f32, s as f32 / segments as f32);
                        let (a, b) = (v * 3.141_592_7, u * 6.283_185_5);
                        let n = [a.sin() * b.cos(), a.cos(), -a.sin() * b.sin()];
                        vertices.push(Vertex { position: n.map(|x| x * 0.5), normal: n, color: u32::MAX, uv: [u * 3., v * 2.] });
                    }
                }
                let mut indices = Vec::new();
                for r in 0..rings {
                    for s in 0..segments {
                        let a = r * (segments + 1) + s;
                        let b = a + segments + 1;
                        indices.extend([a, b, a + 1, a + 1, b, b + 1]);
                    }
                }
                Mesh::new(vertices, indices).unwrap()
            }

            fn cube() -> Mesh {
                let (mut vertices, mut indices) = (Vec::new(), Vec::new());
                for side in 0..6 {
                    let axis = side / 2;
                    let sign = if side % 2 == 0 { 1. } else { -1. };
                    let mut n = [0.; 3];
                    n[axis] = sign;
                    let mut u = [0.; 3];
                    u[(axis + 1) % 3] = 0.5;
                    let v = cross(n, u);
                    let start = vertices.len() as u32;
                    for (a, b) in [(-1., -1.), (1., -1.), (1., 1.), (-1., 1.)] {
                        let position = std::array::from_fn(|k| n[k] * 0.5 + u[k] * a + v[k] * b);
                        vertices.push(Vertex { position, normal: n, color: u32::MAX, uv: [a, b] });
                    }
                    indices.extend([0, 1, 2, 0, 2, 3].map(|i| start + i));
                }
                Mesh::new(vertices, indices).unwrap()
            }

            fn quad(at: [f32; 3], across: [f32; 3], up: [f32; 3], colors: [u32; 4], bend: f32) -> Mesh {
                let n = unit(cross(across, up));
                let corners = [(-1., -1.), (1., -1.), (1., 1.), (-1., 1.)];
                let uv = [[-0.5, -0.1], [3.2, 0.], [3.2, 2.7], [-0.5, 2.3]];
                let vertices = (0..4)
                    .map(|i| {
                        let (a, b) = corners[i];
                        let position = std::array::from_fn(|k| at[k] + across[k] * a + up[k] * b);
                        Vertex { position, normal: [n[0] + bend * a, n[1], n[2]], color: colors[i], uv: uv[i] }
                    })
                    .collect();
                Mesh::new(vertices, vec![0, 1, 2, 0, 2, 3]).unwrap()
            }

            fn place(at: [f32; 3], size: [f32; 3], turn: f32) -> Matrix {
                let (s, c) = turn.sin_cos();
                [
                    [c * size[0], 0., -s * size[0], 0.],
                    [0., size[1], 0., 0.],
                    [s * size[2], 0., c * size[2], 0.],
                    [at[0], at[1], at[2], 1.],
                ]
            }

            fn picture(r: &mut Random, side: usize, kind: u32) -> Texture {
                let mut rgba = Vec::new();
                for y in 0..side {
                    for x in 0..side {
                        let k = (r.word() >> 27) as u8;
                        let light = if ((x >> 4) ^ (y >> 4)) & 1 == 0 { 220 } else { 120 };
                        rgba.extend(match kind {
                            0 => [light - k, light / 2 + k, 90 + k, 255],
                            1 => [120 + k / 2, 120 + k / 3, 240, 255],
                            2 => [230 - k, 100 + k, k, 255],
                            _ if (x & 15) > 9 || (y & 15) > 9 => [0; 4],
                            _ => [40, 200 - k, 50, 255],
                        });
                    }
                }
                Texture::new(side, side, rgba).unwrap()
            }

            pub fn named(name: &str, width: usize, height: usize, turn: f32) -> Arc<Scene> {
                let r = &mut Random(77);
                let mut scene = Scene::default();
                let mut eye = [0.5 + turn, 1.2, 5.];
                scene.view.background = 0xffc0_a080;
                let light = &mut scene.view.light;
                light.sun = [0.8, 0.78, 0.7];
                light.ambient = [0.35, 0.38, 0.45];
                light.towards_sun = unit([-0.5, 0.8, 0.35]);
                if name.starts_with("balls") {
                    eye = [1. + turn, 2., 5.];
                    let mesh = ball(16, 12);
                    let kind = if name == "balls-unlit" { 0 } else { 1 + u8::from(name == "balls-pbr") };
                    if kind == 2 {
                        light.points.push(PointLight { position: [1.5, 1.2, 1.], range: 6., color: [0.9, 0.4, 0.2] });
                        light.points.push(PointLight { position: [-1.5, 1., 1.5], range: 6., color: [0.2, 0.4, 0.9] });
                    }
                    for i in 0..231 {
                        let at = [(i % 11) as f32 * 0.78 - 3.9, (i / 11 % 7) as f32 * 0.78 - 2.34, (i / 77) as f32 - 1.];
                        let surface = Surface::new(kind, 90, 40);
                        let color = r.word() | 0xff00_0000;
                        scene.instances.push(Instance { mesh: mesh.clone(), transform: place(at, [0.75; 3], 0.), color, surface });
                    }
                } else if name.starts_with("city") {
                    eye = [6. + turn, 7., 15.];
                    if name == "city-shadow" {
                        light.projection = Some(shadow(light.towards_sun, 24.));
                    }
                    if name == "city-fog" {
                        light.fog = Some([8., 45.]);
                        light.fog_color = [0.6, 0.65, 0.75];
                    }
                    let mesh = cube();
                    let ground = place([0., -0.05, 0.], [60., 0.1, 60.], 0.);
                    let surface = Surface::new(1, 128, 0);
                    scene.instances.push(Instance { mesh: mesh.clone(), transform: ground, color: 0xff50_8060, surface: surface.clone() });
                    for _ in 0..400 {
                        let size = [0.4 + r.next(), 0.5 + 3. * r.next(), 0.4 + r.next()];
                        let transform = place([r.signed(14.), size[1] / 2., r.signed(14.)], size, r.signed(0.8));
                        let color = r.word() | 0xff40_4040;
                        scene.instances.push(Instance { mesh: mesh.clone(), transform, color, surface: surface.clone() });
                    }
                } else if name.starts_with("model") {
                    let mut surface = Surface::new(if name == "model-maps" { 2 } else { 1 }, 153, 76);
                    surface.texture = Some(picture(r, 512, 0));
                    if name == "model-maps" {
                        surface.normal_map = Some(picture(r, 512, 1));
                        surface.normal_scale = 0.75;
                        surface.finish_map = Some(picture(r, 512, 2));
                    }
                    let mesh = ball(32, 18);
                    for i in 0..24 {
                        let (x, y) = (i % 6, i / 6);
                        let at = [x as f32 - 2.5, y as f32 - 1.5, (x * y % 3) as f32 * 0.5 - 0.5];
                        let transform = place(at, [1.1; 3], 0.);
                        scene.instances.push(Instance { mesh: mesh.clone(), transform, color: u32::MAX, surface: surface.clone() });
                    }
                } else {
                    let leaves = name.starts_with("leaves");
                    let count = if leaves { 60 } else { 16 };
                    let mut surface = Surface { culls: false, flips_back: true, ..Surface::new(1, 102, 0) };
                    if leaves {
                        surface.texture = Some(picture(r, 256, 3));
                        surface.coverage = Coverage::Mask(0.5);
                    } else {
                        surface.coverage = Coverage::Blend;
                    }
                    for i in 0..count {
                        let step = if name == "leaves-far-first" { count - 1 - i } else { i };
                        let s = if leaves { 0.9 } else { 1.2 };
                        let at = [r.signed(1.6), r.signed(1.), 2. - step as f32 * 0.05];
                        let color = if leaves { 0xfff2_e6ff } else { 0x59ff_f2e6 };
                        let mesh = quad(at, [s, 0., 0.], [0., s, 0.], [u32::MAX; 4], 0.);
                        scene.instances.push(Instance { mesh, transform: IDENTITY, color, surface: surface.clone() });
                    }
                }
                let (matrix, right, up) = camera(eye, width as f32 / height as f32);
                (scene.view.view_proj, scene.view.right, scene.view.up, scene.view.eye) = (matrix, right, up, eye);
                Arc::new(scene)
            }

            #[derive(Debug)]
            struct Rings(f64);
            impl MaterialShader for Rings {
                fn cost(&self) -> f64 {
                    self.0
                }
                fn shade(&self, p: MaterialPoint) -> [f32; 4] {
                    let r = dot(p.local, p.local).sqrt() * 9.;
                    [r.sin() * 0.5 + 0.5, p.color[1] * p.screen[0], p.normal[2].abs() * p.world[1].abs(), 1.]
                }
            }

            pub fn mixed(seed: u32) -> (Arc<Scene>, usize, usize) {
                let r = &mut Random(seed.wrapping_mul(0x9e37_79b9) | 1);
                let (width, height) = (1 + r.word() as usize % 120, 1 + r.word() as usize % 90);
                let mut scene = Scene::default();
                let eye = [r.signed(2.), r.signed(2.), 1.5 + r.next() * 4.];
                let (matrix, right, up) = camera(eye, width as f32 / height as f32);
                let view = &mut scene.view;
                (view.view_proj, view.right, view.up, view.eye) = (matrix, right, up, eye);
                view.background = r.word();
                view.ascii = r.some(0.08);
                view.linear = !view.ascii && r.some(0.08);
                let light = &mut view.light;
                light.sun = if r.some(0.9) { r.tint() } else { [0.; 3] };
                light.ambient = r.tint();
                light.towards_sun = unit([r.signed(1.), 0.1 + r.next(), r.signed(1.)]);
                for _ in 0..(r.word() % 6).saturating_sub(1) {
                    let range = if r.some(0.05) { 0. } else { 0.5 + 6. * r.next() };
                    light.points.push(PointLight { position: r.point(2.5), range, color: r.tint().map(|c| c * 2.) });
                }
                if r.some(0.3) {
                    for _ in 0..=r.word() % 5 {
                        let a = r.point(1.5);
                        light.contacts.push(Contact::new(a, [a[0], a[1] + r.next(), a[2]], 0.05 + 0.4 * r.next()));
                    }
                }
                if r.some(0.35) {
                    let near = 1. + r.next() * 3.;
                    light.fog = Some([near, near + r.next() * 5.]);
                }
                light.fog_color = r.tint();
                if r.some(0.25) {
                    light.mist = r.next();
                }
                if r.some(0.3) {
                    light.clouds = Some(Clouds::new([r.next(), 0.5 + r.next() * 3., r.next(), r.next()], [r.next(), r.next()]));
                }
                if r.some(0.5) {
                    light.projection = Some(shadow(light.towards_sun, 5.));
                    (light.strength, light.shadow_ambient) = (r.next(), r.next());
                }
                let flat = r.some(0.15);
                for _ in 0..1 + r.word() % 14 {
                    let mut surface = Surface::new((r.word() % 3) as u8, r.word() as u8, r.word() as u8);
                    (surface.culls, surface.flips_back, surface.receives) = (r.some(0.4), r.some(0.5), r.some(0.9));
                    let wrap = |r: &mut Random| [WrapMode::Repeat, WrapMode::Clamp, WrapMode::Mirror][r.word() as usize % 3];
                    surface.wrap = Wrap { u: wrap(r), v: wrap(r) };
                    surface.emission_wrap = Wrap { u: wrap(r), v: wrap(r) };
                    if !flat {
                        let image = |r: &mut Random, holes: bool| {
                            let (w, h) = (1 + r.word() as usize % 17, 1 + r.word() as usize % 17);
                            let mut rgba = Vec::new();
                            for _ in 0..w * h {
                                let a = if !holes || r.some(0.4) { 255 } else if r.some(0.5) { 0 } else { r.word() as u8 };
                                let c = r.word().to_le_bytes();
                                rgba.extend([c[0].min(a), c[1].min(a), c[2].min(a), a]);
                            }
                            Texture::new(w, h, rgba).unwrap()
                        };
                        let mode = r.word() % 3;
                        surface.coverage = [Coverage::Opaque, Coverage::Mask(r.next()), Coverage::Blend][mode as usize];
                        surface.texture = r.some(0.6).then(|| image(r, true));
                        surface.normal_map = r.some(0.3).then(|| image(r, false));
                        surface.normal_scale = r.signed(1.5);
                        surface.finish_map = r.some(0.3).then(|| image(r, false));
                        if r.some(0.3) {
                            surface.emission = r.tint();
                            surface.emission_texture = r.some(0.5).then(|| image(r, false));
                        }
                    }
                    if !flat && !scene.view.ascii && !scene.view.linear && r.some(0.15) {
                        let cost = [10., 5e4, 4e5, 4e6][r.word() as usize % 4];
                        surface.shader = Some(Arc::new(Rings(cost)));
                    }
                    let blend = surface.coverage == Coverage::Blend;
                    let color = if blend { r.word() } else { r.word() | 0xff00_0000 };
                    let (mesh, transform) = match r.word() % 4 {
                        0 => (cube(), place(r.point(1.8), [0.2 + r.next() * 1.5, 0.2 + r.next() * 1.5, 0.8], r.signed(3.))),
                        1 => (ball(3 + r.word() % 12, 3 + r.word() % 9), place(r.point(1.8), [0.4 + r.next() * 1.5; 3], r.signed(3.))),
                        _ => {
                            let s = 0.2 + r.next() * 2.;
                            let a = r.signed(3.1);
                            let across = [a.cos() * s, r.signed(0.4) * s, a.sin() * s];
                            let up = [r.signed(0.5) * s, s, r.signed(0.5) * s];
                            let colors = if r.some(0.5) { [u32::MAX; 4] } else { [r.word(), r.word(), r.word(), r.word()] };
                            let bend = if r.some(0.3) { 0. } else { r.signed(0.5) };
                            (quad(r.point(1.6), across, up, colors, bend), IDENTITY)
                        }
                    };
                    scene.instances.push(Instance { mesh, transform, color, surface });
                }
                let _ = sub([0.; 3], [0.; 3]);
                (Arc::new(scene), width, height)
            }

            pub fn renderer(lanes: usize) -> Renderer {
                let mut renderer = Renderer::default();
                renderer.set_lanes(lanes);
                renderer
            }
        }
    };
}
copy!(old, before);
copy!(new, after);

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let count: u32 = args.get(1).and_then(|n| n.parse().ok()).unwrap_or(5);
    match args.first().map(String::as_str) {
        Some("check") => check(count),
        Some("time") => time(count as usize, &args[2..]),
        _ => eprintln!("raster-pair check COUNT | raster-pair time ROUNDS [SCENE...]"),
    }
}

fn check(count: u32) {
    let (mut a, mut b) = ([1, 6].map(old::renderer), [1, 6].map(new::renderer));
    let mut painted = 0_u64;
    for seed in 1..=count {
        let (left, width, height) = old::mixed(seed);
        let (right, ..) = new::mixed(seed);
        for lane in 0..2 {
            let x = a[lane].draw(&left, width, height).unwrap();
            let y = b[lane].draw(&right, width, height).unwrap();
            let same = x.pixels == y.pixels
                && x.info == y.info
                && x.depth.iter().zip(y.depth).all(|(a, b)| a.to_bits() == b.to_bits());
            assert!(same, "scene {seed}, {width}x{height}, renderer {lane} differs");
            painted += x.pixels.as_chunks::<4>().0.iter().filter(|p| **p != left.view.background.to_le_bytes()).count() as u64;
            assert_eq!(x.pixels, b[lane].draw_shared(&right, width, height).unwrap().pixels, "scene {seed}, shared");
        }
    }
    println!("{count} scenes are the same with 1 and 6 lanes and with the worker pool, {painted} painted pixels");
}

fn time(rounds: usize, chosen: &[String]) {
    let names = [
        "balls-unlit", "city", "balls-lit", "balls-pbr", "city-fog", "city-shadow", "model", "model-maps", "leaves",
        "leaves-far-first", "glass",
    ];
    println!("{:18} {:>10} {:>5} {:>9} {:>9} {:>7}", "scene", "size", "lanes", "before", "after", "times");
    for (width, height, lanes) in [(800, 600, 1), (1920, 1080, 6)] {
        for name in names.into_iter().filter(|n| chosen.is_empty() || chosen.iter().any(|c| c == n)) {
            let (left, right) = ([0., 0.2].map(|t| old::named(name, width, height, t)), [0., 0.2].map(|t| new::named(name, width, height, t)));
            let (mut a, mut b) = (old::renderer(lanes), new::renderer(lanes));
            for i in 0..2 {
                let x = a.draw_shared(&left[i], width, height).unwrap();
                assert_eq!(x.pixels, b.draw_shared(&right[i], width, height).unwrap().pixels, "{name} differs");
            }
            let mut times = [Vec::new(), Vec::new()];
            for round in 0..rounds {
                for turn in 0..2 {
                    let which = (round + turn) % 2;
                    let mut slots = Vec::new();
                    for i in 0..10 {
                        let start = Instant::now();
                        if which == 0 {
                            a.draw_shared(&left[i % 2], width, height).unwrap();
                        } else {
                            b.draw_shared(&right[i % 2], width, height).unwrap();
                        }
                        slots.push(start.elapsed().as_secs_f64() * 1000.);
                    }
                    slots.sort_by(f64::total_cmp);
                    times[which].push(slots[5]);
                }
            }
            for t in &mut times {
                t.sort_by(f64::total_cmp);
            }
            let [x, y] = [&times[0], &times[1]].map(|t| t[t.len() / 2]);
            println!("{name:18} {:>10} {lanes:>5} {x:>9.2} {y:>9.2} {:>7.2}", format!("{width}x{height}"), x / y);
        }
    }
}
