import * as THREE from "three";
import { chapters, yard, type Chapter, type Room } from "@/lib/yard";
import { moving, services, type ServiceId } from "@/lib/stack";
import { ramp } from "@/lib/story";
import { Interior } from "./interior";
import { box, containerGeometry, outlineGeometry, plinth, plinthGeometry, shellGeometry } from "./geometry";
import { glowTexture, labelTexture, liveryTexture } from "./livery";
import { glassMaterial, groundMaterial, maxFootprints, paintDepthMaterial, paintMaterial, type PaintUniforms } from "./materials";
import { between, copyPose, inspected, isLoaded, migrationColumn, network, passage, pose, sharedGlassHeight, sharedKernel, shot, tierOf, volumePlace, volumeSize, yardGrid, type Pose, type Shot } from "./poses";

const lampColors = [new THREE.Color("#5d6468"), new THREE.Color("#ffb21c").multiplyScalar(1.5), new THREE.Color("#2fe05a").multiplyScalar(1.5)];
const alarmColor = new THREE.Color("#ff2d1a").multiplyScalar(1.7);
/** Day and night on the yard. */
const themes = {
  light: { sun: 2.5, sunColor: "#fff6ea", rim: 0, room: 0.72, shadow: 0.2, shade: 0.42, pool: 0, ink: "#4b555a", kernel: "#1b2126", glass: "#1d4d7a", glow: 0.35, halo: 0.12, outline: "#14181b" },
  dark: { sun: 1.5, sunColor: "#e6edff", rim: 2.4, room: 0.42, shadow: 0.55, shade: 0.75, pool: 0.3, ink: "#93a2ab", kernel: "#46525b", glass: "#9fd2ff", glow: 1, halo: 0.42, outline: "#ffffff" },
};
type Theme = (typeof themes)["light"];

class Unit {
  readonly root = new THREE.Group();
  readonly hit: THREE.Mesh;
  readonly uniforms: PaintUniforms;
  current: Pose | null = null;
  lift = 0;
  /** When it was last started by hand, for the small hop. */
  startedAt = -10_000;
  wasStopped = false;
  glow = 0;
  halo = 0;
  /** A small sideways shake, passed on to whatever stands on top. */
  rumble = 0;
  private readonly body: THREE.Mesh;
  private readonly outline: THREE.LineSegments<THREE.BufferGeometry, THREE.LineBasicMaterial>;
  private readonly kernel: THREE.Mesh;
  private readonly label: THREE.Mesh<THREE.BufferGeometry, THREE.MeshBasicMaterial>;
  private readonly glass: THREE.Mesh<THREE.BufferGeometry, THREE.ShaderMaterial>;
  private readonly light: THREE.Sprite;
  private readonly inner = new THREE.Group();

  constructor(readonly id: ServiceId, private readonly paint: string, livery: THREE.Texture, shared: SharedParts) {
    this.uniforms = {
      uPaint: { value: new THREE.Color(paint) },
      uLivery: { value: livery },
      uBuild: { value: 0 },
      uOn: { value: 1 },
      uLamp: { value: new THREE.Color() },
      uLift: { value: 0 },
      uOpen: { value: 0 },
      uGlow: { value: 0 },
    };
    this.body = new THREE.Mesh(shared.container, paintMaterial(this.uniforms));
    this.body.customDepthMaterial = paintDepthMaterial(this.uniforms);
    this.body.castShadow = true;
    this.body.receiveShadow = true;
    this.outline = new THREE.LineSegments(shared.outline, new THREE.LineBasicMaterial({ transparent: true }));
    this.kernel = new THREE.Mesh(shared.plinth, shared.plinthMaterial);
    this.kernel.castShadow = true;
    this.kernel.receiveShadow = true;
    this.label = new THREE.Mesh(shared.labelPlane, new THREE.MeshBasicMaterial({ map: shared.kernelLabel, transparent: true, toneMapped: false, depthWrite: false }));
    this.label.position.set(0, -plinth.height / 2, plinth.width / 2 + 0.003);
    this.glass = new THREE.Mesh(shared.glass, glassMaterial(shared.glassSize));
    this.glass.renderOrder = 3;
    this.hit = new THREE.Mesh(shared.hit, shared.invisible);
    this.hit.userData.service = id;
    this.light = new THREE.Sprite(new THREE.SpriteMaterial({
        map: shared.halo,
        // Adds light but no coverage, so it also glows where the page shows through.
        blending: THREE.CustomBlending,
        blendSrc: THREE.SrcAlphaFactor,
        blendDst: THREE.OneFactor,
        blendSrcAlpha: THREE.ZeroFactor,
        blendDstAlpha: THREE.OneFactor,
        transparent: true,
        depthWrite: false,
        toneMapped: false,
      }));
    this.light.position.set(box.length / 2 - 0.2, box.height - 0.2, box.width / 2 + 0.05);
    this.light.scale.setScalar(0.85);
    this.inner.add(this.body, this.light);
    this.root.add(this.inner, this.outline, this.kernel, this.label, this.glass, this.hit);
  }

  /** Puts something inside, so it leans and moves with the container. */
  hold(object: THREE.Object3D) {
    this.inner.add(object);
  }

  dress(theme: Theme) {
    this.glow = theme.glow;
    this.halo = theme.halo;
    this.outline.material.color.set(this.paint).lerp(new THREE.Color(theme.outline), 0.35);
    this.glass.material.uniforms.uTint.value.set(theme.glass);
  }

  apply(p: Pose) {
    this.root.position.set(p.x, p.y, p.z);
    this.root.rotation.y = p.turn;
    this.inner.position.x = this.rumble + Math.sin(performance.now() * 0.07) * 0.018 * p.shake;
    this.uniforms.uOpen.value = p.open;
    this.body.visible = p.build > 0.004;
    this.uniforms.uBuild.value = p.build;
    this.uniforms.uOn.value = p.on;
    this.uniforms.uLift.value = this.lift;
    const low = Math.min(1, Math.floor(p.lamp));
    this.uniforms.uLamp.value.copy(lampColors[low]).lerp(lampColors[low + 1], p.lamp - low).lerp(alarmColor, p.alarm);
    const lit = Math.max(Math.min(1, p.lamp), p.alarm) * ramp(p.build, 0.85, 1);
    this.uniforms.uGlow.value = this.glow * lit;
    this.light.visible = lit > 0.02;
    this.light.material.color.copy(this.uniforms.uLamp.value).multiplyScalar(this.halo * lit * (1 + p.alarm));
    this.outline.visible = p.outline > 0.01;
    this.outline.material.opacity = p.outline * 0.75;
    const kernel = Math.min(1, p.kernel);
    this.kernel.visible = kernel > 0.01;
    this.kernel.scale.set(1, Math.max(0.01, kernel), 1);
    this.label.visible = p.label > 0.01 && kernel > 0.9;
    this.label.material.opacity = p.label;
    this.glass.visible = p.glass > 0.01;
    this.glass.scale.y = Math.max(0.01, p.glass);
    this.glass.material.uniforms.uAmount.value = Math.min(1, p.glass * 4);
    this.glass.material.uniforms.uLid.value = ramp(p.glass, 0.96, 1);
  }
}

type SharedParts = {
  container: THREE.BufferGeometry;
  outline: THREE.BufferGeometry;
  plinth: THREE.BufferGeometry;
  plinthMaterial: THREE.Material;
  labelPlane: THREE.BufferGeometry;
  kernelLabel: THREE.Texture;
  glass: THREE.BufferGeometry;
  glassSize: THREE.Vector3;
  hit: THREE.BufferGeometry;
  invisible: THREE.Material;
  halo: THREE.Texture;
};

function studio(renderer: THREE.WebGLRenderer) {
  const room = new THREE.Scene();
  room.background = new THREE.Color(0.62, 0.65, 0.68);
  const light = (color: string, strength: number, size: [number, number], at: [number, number, number]) => {
    const panel = new THREE.Mesh(new THREE.PlaneGeometry(...size), new THREE.MeshBasicMaterial({ color: new THREE.Color(color).multiplyScalar(strength), side: THREE.DoubleSide }));
    panel.position.set(...at);
    panel.lookAt(0, 0, 0);
    room.add(panel);
  };
  light("#ffffff", 5, [9, 5], [-3, 8, 3]);
  light("#fff4e6", 3, [3, 7], [9, 3, 2]);
  light("#dcebff", 2.4, [3, 7], [-9, 3, 4]);
  light("#30363a", 1, [30, 30], [0, -4, 0]);
  const generator = new THREE.PMREMGenerator(renderer);
  const target = generator.fromScene(room, 0.03);
  generator.dispose();
  room.traverse((object) => {
    if (object instanceof THREE.Mesh) {
      object.geometry.dispose();
      object.material.dispose();
    }
  });
  return target;
}

export type YardOptions = { canvas: HTMLCanvasElement; display: string; mono: string; onReady: () => void };

/** The whole 3D scene. It draws only while something moves. */
export class YardWorld {
  private readonly renderer: THREE.WebGLRenderer;
  private readonly scene = new THREE.Scene();
  private readonly camera = new THREE.PerspectiveCamera(24, 1, 1, 80);
  private readonly environment: THREE.WebGLRenderTarget;
  private readonly units: Unit[];
  private readonly copies: Unit[];
  private readonly drums: { mover: THREE.Mesh; original: THREE.Mesh }[];
  private readonly sharedLabels: Record<"kernels" | "migration", THREE.Mesh<THREE.BufferGeometry, THREE.MeshBasicMaterial>>;
  private readonly sharedGlass: Record<"kernels" | "migration", THREE.Mesh<THREE.BufferGeometry, THREE.ShaderMaterial>>;
  private readonly ground = groundMaterial();
  private readonly raycaster = new THREE.Raycaster();
  private readonly pointer = new THREE.Vector2(0, 0);
  private readonly sun = new THREE.DirectionalLight("#ffffff", 1);
  private readonly rim = new THREE.DirectionalLight("#8fb8ff", 0);
  private readonly shadows = new THREE.ShadowMaterial({ color: "#0e151b" });
  private readonly plinthMaterial = new THREE.MeshStandardMaterial({ roughness: 0.55 });
  private readonly interior: Interior;
  private turned = 0;
  private turnedAt = 0;
  private frameOf: Room | null = null;
  /** Without a mouse nothing moves the view, so there it sways by itself and turns with the scroll. */
  private readonly handheld = window.matchMedia("(pointer: coarse)").matches;
  private readonly look = { x: 0, y: 0, turn: 0, scroll: 0 };
  private view: Shot | null = null;
  private size = { width: 1, height: 1 };
  private frame = 0;
  private last = 0;
  private opened = -1;
  private active = false;
  private announced = false;

  constructor(private readonly options: YardOptions) {
    this.renderer = new THREE.WebGLRenderer({ canvas: options.canvas, antialias: true, alpha: true, powerPreference: "high-performance" });
    this.renderer.toneMapping = THREE.NeutralToneMapping;
    this.renderer.toneMappingExposure = 1.02;
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFShadowMap;
    this.environment = studio(this.renderer);
    this.scene.environment = this.environment.texture;

    const sun = this.sun;
    sun.position.set(-6, 11, 7);
    sun.castShadow = true;
    sun.shadow.mapSize.set(2048, 2048);
    sun.shadow.radius = 5;
    sun.shadow.normalBias = 0.03;
    sun.shadow.bias = -0.0004;
    Object.assign(sun.shadow.camera, { left: -8, right: 8, top: 8, bottom: -8, near: 1, far: 30 });
    this.rim.position.set(7, 6, -9);
    this.scene.add(sun, this.rim);

    const floor = new THREE.PlaneGeometry(60, 60).rotateX(-Math.PI / 2);
    this.ground.uniforms.uColumns.value = yardGrid.column;
    this.ground.uniforms.uRow.value = yardGrid.row;
    const drawn = new THREE.Mesh(floor, this.ground);
    drawn.renderOrder = -2;
    const shadows = new THREE.Mesh(floor, this.shadows);
    shadows.receiveShadow = true;
    shadows.position.y = 0.002;
    shadows.renderOrder = -1;
    this.scene.add(drawn, shadows);

    const kernelLabel = labelTexture("Its own Linux kernel", options.display, plinth.length / plinth.height);
    const glassSize = new THREE.Vector3(plinth.length, box.height + 0.2, plinth.width);
    const shared: SharedParts = {
      container: containerGeometry(),
      outline: outlineGeometry(),
      plinth: plinthGeometry(),
      plinthMaterial: this.plinthMaterial,
      labelPlane: new THREE.PlaneGeometry(plinth.length, plinth.height),
      kernelLabel,
      glass: shellGeometry(glassSize.x, glassSize.y, glassSize.z),
      glassSize,
      hit: new THREE.BoxGeometry(box.length, box.height, box.width).translate(0, box.height / 2, 0),
      invisible: new THREE.MeshBasicMaterial({ visible: false }),
      halo: glowTexture(),
    };
    const liveries = new Map(services.map((service) => [service.id, liveryTexture(service, options.display, options.mono)]));
    const unit = (id: ServiceId) => {
      const service = services.find((candidate) => candidate.id === id);
      const livery = liveries.get(id);
      if (!service || !livery) throw new Error(`There is no service called ${id}.`);
      const made = new Unit(id, service.paint, livery, shared);
      this.scene.add(made.root);
      return made;
    };
    this.units = services.map((service) => unit(service.id));
    this.copies = moving.map((id) => unit(id));
    this.interior = new Interior(options.display, options.mono);
    this.units.find((candidate) => candidate.id === inspected)?.hold(this.interior.root);

    const drum = new THREE.LatheGeometry(
      [[0, 0], [0.4, 0], [volumeSize.radius, 0.02], [0.42, 0.15], [0.39, 0.17], [0.42, 0.19], [0.42, 0.32], [0.39, 0.34], [0.42, 0.36], [0.42, 0.49], [0.4, volumeSize.height], [0, volumeSize.height]].map(([x, y]) => new THREE.Vector2(x, y)),
      40
    );
    this.drums = moving.map(() => {
      const make = (opacity: number) => {
        const mesh = new THREE.Mesh(drum, new THREE.MeshStandardMaterial({ color: "#f3f1ea", roughness: 0.35, metalness: 0.1, transparent: opacity < 1, opacity }));
        mesh.castShadow = opacity === 1;
        mesh.visible = false;
        this.scene.add(mesh);
        return mesh;
      };
      return { mover: make(1), original: make(0.45) };
    });

    const sharedLabel = (text: string, width: number, x: number, z: number) => {
      const mesh = new THREE.Mesh(
        new THREE.PlaneGeometry(width, plinth.height),
        new THREE.MeshBasicMaterial({ map: labelTexture(text, options.display, width / plinth.height), transparent: true, toneMapped: false, depthWrite: false })
      );
      mesh.position.set(x, plinth.height / 2, z + 0.004);
      this.scene.add(mesh);
      return mesh;
    };
    const depth = plinth.width * 3;
    this.sharedLabels = {
      kernels: sharedLabel("One Linux kernel for all of them", plinth.length * 2, 0, depth / 2),
      migration: sharedLabel("Docker Desktop", plinth.length, -migrationColumn, depth / 2),
    };
    const sharedShell = (width: number, x: number, height: number) => {
      const size = new THREE.Vector3(width, height, depth);
      const mesh = new THREE.Mesh(shellGeometry(size.x, size.y, size.z), glassMaterial(size));
      mesh.position.set(x, plinth.height, 0);
      mesh.renderOrder = 4;
      this.scene.add(mesh);
      return mesh;
    };
    this.sharedGlass = {
      kernels: sharedShell(plinth.length * 2, 0, sharedGlassHeight.kernels),
      migration: sharedShell(plinth.length, -migrationColumn, sharedGlassHeight.migration),
    };
  }

  setTheme(name: keyof typeof themes) {
    const theme = themes[name];
    this.sun.intensity = theme.sun;
    this.sun.color.set(theme.sunColor);
    this.rim.intensity = theme.rim;
    this.scene.environmentIntensity = theme.room;
    this.shadows.opacity = theme.shadow;
    this.plinthMaterial.color.set(theme.kernel);
    this.ground.uniforms.uShadeStrength.value = theme.shade;
    this.ground.uniforms.uPool.value = theme.pool;
    this.ground.uniforms.uInk.value.set(theme.ink);
    [...this.units, ...this.copies].forEach((unit) => unit.dress(theme));
    Object.values(this.sharedGlass).forEach((glass) => glass.material.uniforms.uTint.value.set(theme.glass));
    this.wake();
  }

  /** Turns the yard by hand. It turns back once the page moves on. */
  turn(by: number) {
    this.turned = THREE.MathUtils.clamp(this.turned + by, -1.1, 1.1);
    this.turnedAt = yard.position;
    this.wake();
  }

  resize(width: number, height: number) {
    this.size = { width, height };
    this.frameOf = null;
    const ratio = Math.min(window.devicePixelRatio, 1.75, Math.sqrt(3_400_000 / (width * height)));
    this.renderer.setPixelRatio(Math.max(1, ratio));
    this.renderer.setSize(width, height, false);
    this.wake();
  }

  setActive(active: boolean) {
    this.active = active;
    if (active) this.wake();
    else {
      cancelAnimationFrame(this.frame);
      window.clearTimeout(this.frame);
      this.frame = 0;
    }
  }

  point(x: number, y: number) {
    this.pointer.set((x / this.size.width) * 2 - 1, 1 - (y / this.size.height) * 2);
    this.wake();
  }

  /** The container under a point of the screen, while the stack of the first chapter is in view. */
  serviceAt(x: number, y: number): ServiceId | null {
    if (yard.position > 0.3) return null;
    this.raycaster.setFromCamera(new THREE.Vector2((x / this.size.width) * 2 - 1, 1 - (y / this.size.height) * 2), this.camera);
    const [first] = this.raycaster.intersectObjects(this.units.map((unit) => unit.hit), false);
    return first ? (first.object.userData.service as ServiceId) : null;
  }

  wake() {
    if (!this.active || this.frame) return;
    this.last = performance.now();
    this.frame = requestAnimationFrame(this.tick);
  }

  private readonly tick = (now: number) => {
    this.frame = 0;
    const delta = Math.min(0.1, (now - this.last) / 1000);
    this.last = now;
    if (this.opened < 0) this.opened = now;
    const busy = this.update(delta, now);
    this.renderer.render(this.scene, this.camera);
    if (!this.announced) {
      this.announced = true;
      this.options.onReady();
    }
    if (!this.active) return;
    if (busy) this.frame = requestAnimationFrame(this.tick);
    else if (this.handheld) this.frame = window.setTimeout(() => (this.frame = requestAnimationFrame(this.tick)), 24);
  };

  private update(delta: number, now: number) {
    const { from, to, mix } = between(yard.position);
    const ease = 1 - Math.exp(-delta * 9);
    let moved = 0;
    const near = (current: number, target: number) => {
      const next = current + (target - current) * ease;
      moved = Math.max(moved, Math.abs(target - next));
      return next;
    };

    const age = (now - this.opened) / 1000;
    const opening = age < 1.9;
    const settle = (unit: Unit, target: Pose) => {
      // After a jump across the page, a container is taken down and built again instead of sliding through the others.
      const isFar = unit.current && Math.hypot(target.x - unit.current.x, target.z - unit.current.z) + Math.abs(target.y - unit.current.y) > 1.2;
      if (unit.current && isFar) {
        const height = Math.max(unit.current.build, unit.current.outline, unit.current.kernel, unit.current.glass);
        if (height < 0.04) unit.current = { ...target, build: 0, outline: 0, kernel: 0, glass: 0, label: 0, markings: 0 };
        else target = { ...unit.current, build: 0, outline: 0, kernel: 0, glass: 0, label: 0, markings: 0, open: 0, shake: 0, alarm: 0 };
      }
      if (!unit.current) unit.current = { ...target };
      else for (const key of Object.keys(target) as (keyof Pose)[]) unit.current[key] = near(unit.current[key], target[key]);
      if (target.shake > 0.02) moved = 1;
      unit.lift = near(unit.lift, yard.hovered === unit.id && yard.position < 0.3 ? 1 : 0);
      unit.apply(unit.current);
    };

    if (Math.abs(yard.position - this.turnedAt) > 0.25) this.turned = 0;
    for (const unit of this.units) {
      const stopped = yard.stopped.has(unit.id);
      if (unit.wasStopped && !stopped) unit.startedAt = now;
      unit.wasStopped = stopped;
    }
    const onStack = yard.position < 0.5;
    this.units.forEach((unit, index) => {
      const a = pose(from, unit.id, yard.progress[from], yard.stopped.has(unit.id));
      const b = pose(to, unit.id, yard.progress[to], yard.stopped.has(unit.id));
      const target = passage(a, b, mix, from === "hero" ? tierOf(unit.id) : 2);
      if (opening && onStack) {
        const order = [0, 2, 1, 3, 4, 5][index];
        const start = 0.08 + order * 0.13;
        const landed = Math.min(1, Math.max(0, (age - start) / 0.62));
        const fall = 1 - Math.pow(1 - landed, 4);
        unit.current = { ...target, y: target.y + (1 - fall) * 1.5, build: ramp(age, start, start + 0.55), lamp: age > start + 0.75 ? target.lamp : 1, markings: target.markings * fall };
        unit.apply(unit.current);
        moved = 1;
        return;
      }
      const since = (now - unit.startedAt) / 1000;
      const isStarting = since < 0.8 && onStack;
      // Only what carries nothing can hop. Anything below it shakes, and the containers on top shake along.
      const hop = isStarting && !isLoaded(unit.id) ? Math.sin(Math.min(1, since / 0.34) * Math.PI) * 0.16 : 0;
      unit.rumble = 0;
      for (const other of this.units) {
        const time = (now - other.startedAt) / 1000;
        if (!onStack || time > 0.8 || !isLoaded(other.id) || tierOf(other.id) > tierOf(unit.id)) continue;
        if (other !== unit && Math.abs((other.current?.x ?? 0) - (unit.current?.x ?? 0)) > box.length) continue;
        if (other !== unit && tierOf(other.id) === tierOf(unit.id)) continue;
        unit.rumble += Math.sin(time * 75) * 0.014 * (1 - time / 0.8);
      }
      settle(unit, isStarting ? { ...target, lamp: 1 } : target);
      if (hop > 0 && unit.current) unit.root.position.y = unit.current.y + hop;
      if (since < 0.9) moved = 1;
    });
    const opened = this.units.find((unit) => unit.id === inspected)?.current;
    this.interior.apply(opened?.open ?? 0, opened?.build ?? 0, yard.progress.files, (this.view?.around ?? 0) + this.look.turn + this.look.scroll);

    const migrating = chapterWeight("migration", from, to, mix);
    this.copies.forEach((unit) => {
      const target = copyPose(unit.id, yard.progress.migration);
      settle(unit, { ...target, build: target.build * migrating, outline: target.outline * migrating, kernel: target.kernel * migrating, glass: target.glass * migrating });
      unit.root.visible = migrating > 0.01;
    });
    this.drums.forEach(({ mover, original }, index) => {
      const place = volumePlace(index, yard.progress.migration);
      const size = place.shown * migrating;
      mover.visible = size > 0.01;
      original.visible = mover.visible;
      mover.scale.setScalar(Math.max(0.01, size));
      original.scale.setScalar(Math.max(0.01, size));
      mover.position.set(place.x, place.y, place.z);
      original.position.set(place.from.x, place.from.y, place.from.z);
    });

    const share = { kernels: 0, migration: 0 };
    for (const [chapter, weight] of [[from, 1 - mix], [to, mix]] as const) {
      const { label, amount } = sharedKernel(chapter, yard.progress[chapter]);
      share[label] += from === to ? 0 : amount * weight;
      if (from === to && chapter === to) share[label] = amount;
    }
    for (const key of ["kernels", "migration"] as const) {
      const amount = ramp(share[key], 0.86, 1);
      this.sharedLabels[key].visible = amount > 0.01;
      this.sharedLabels[key].material.opacity = amount;
      this.sharedGlass[key].visible = amount > 0.01;
      this.sharedGlass[key].material.uniforms.uAmount.value = amount;
      this.sharedGlass[key].material.uniforms.uLid.value = key === "kernels" ? 1 : 0;
    }

    const wire = network(from, yard.progress[from]) * (1 - mix) + (from === to ? 0 : network(to, yard.progress[to]) * mix);
    this.ground.uniforms.uNetwork.value = wire;
    if (wire > 0) {
      this.ground.uniforms.uTime.value = (now / 1000) % 1000;
      moved = 1;
    }
    this.shade();
    if (this.handheld) this.pointer.set(Math.sin(now / 2300) * 1.25, Math.cos(now / 3100) * 0.7);
    this.frameShot(blendShot(shot(from, yard.progress[from]), shot(to, yard.progress[to]), mix), near);
    return moved > 0.0006;
  }

  private shade() {
    const places = this.ground.uniforms.uPlaces.value as THREE.Vector4[];
    const shapes = this.ground.uniforms.uShapes.value as THREE.Vector4[];
    [...this.units, ...this.copies].slice(0, maxFootprints).forEach((unit, index) => {
      const p = unit.current;
      if (!p || !unit.root.visible) {
        places[index].w = 0;
        shapes[index].z = 0;
        return;
      }
      const onKernel = p.kernel > 0.5;
      const height = onKernel ? 0 : p.y;
      places[index].set(p.x, p.z, p.turn, Math.max(p.build, p.kernel) * Math.exp(-height * 1.6));
      shapes[index].set((onKernel ? plinth.length : box.length) / 2, (onKernel ? plinth.width : box.width) / 2, p.markings * Math.exp(-p.y * 3), height);
    });
  }

  private frameShot(target: Shot, near: (current: number, target: number) => number) {
    if (!this.view) this.view = { ...target, target: [...target.target] };
    const view = this.view;
    for (const key of ["around", "above", "width", "height"] as const) view[key] = near(view[key], target[key]);
    view.target = [near(view.target[0], target.target[0]), near(view.target[1], target.target[1]), near(view.target[2], target.target[2])];
    if (this.handheld) {
      // The sway never ends, so it does not count as something that still has to settle.
      this.look.x += (this.pointer.x - this.look.x) * 0.1;
      this.look.y += (this.pointer.y - this.look.y) * 0.1;
    } else {
      this.look.x = near(this.look.x, this.pointer.x);
      this.look.y = near(this.look.y, this.pointer.y);
    }
    this.look.turn = near(this.look.turn, this.turned);

    const { width, height } = this.size;
    const { from, to, mix } = between(yard.position);
    const swing = this.handheld ? 0.62 : 0.2;
    const scrolled = ((yard.progress[from] - 0.5) * (1 - mix) + (yard.progress[to] - 0.5) * mix) * swing * (yard.position < 0.001 ? 0 : 1);
    this.look.scroll = near(this.look.scroll, scrolled);
    const whole = { x: 0, y: 0, width, height };
    const a = yard.rooms[from] ?? whole;
    const b = yard.rooms[to] ?? whole;
    const wanted = { x: a.x + (b.x - a.x) * mix, y: a.y + (b.y - a.y) * mix, width: a.width + (b.width - a.width) * mix, height: a.height + (b.height - a.height) * mix };
    const room = (this.frameOf ??= { ...wanted });
    for (const key of ["x", "y", "width", "height"] as const) room[key] = near(room[key] / height, wanted[key] / height) * height;
    const area = {
      width: room.width / width,
      height: room.height / height,
      right: (room.x + room.width / 2) / width - 0.5,
      down: (room.y + room.height / 2) / height - 0.5,
    };
    const aspect = width / height;
    const half = Math.tan(THREE.MathUtils.degToRad(this.camera.fov / 2));
    const distance = Math.max(view.height / (2 * half * area.height), (view.width * (this.handheld ? 0.94 : 1)) / (2 * half * aspect * area.width));
    const around = view.around + this.look.turn + this.look.scroll + this.look.x * 0.05;
    const above = view.above - this.look.y * 0.025;
    this.camera.position.set(
      view.target[0] + Math.sin(around) * Math.cos(above) * distance,
      view.target[1] + Math.sin(above) * distance,
      view.target[2] + Math.cos(around) * Math.cos(above) * distance
    );
    this.camera.lookAt(...view.target);
    this.camera.near = Math.max(0.5, distance - 14);
    this.camera.far = distance + 40;
    this.camera.aspect = aspect;
    this.camera.setViewOffset(width, height, -area.right * width, -area.down * height, width, height);
  }

  dispose() {
    this.setActive(false);
    this.scene.traverse((object) => {
      if (!(object instanceof THREE.Mesh) && !(object instanceof THREE.LineSegments) && !(object instanceof THREE.Sprite)) return;
      object.geometry.dispose();
      for (const material of [object.material].flat() as (THREE.Material & { map?: THREE.Texture | null })[]) {
        material.map?.dispose();
        material.dispose();
      }
      object.customDepthMaterial?.dispose();
    });
    this.units.forEach((unit) => unit.uniforms.uLivery.value.dispose());
    this.environment.dispose();
    this.renderer.dispose();
  }
}

function chapterWeight(chapter: Chapter, from: Chapter, to: Chapter, mix: number) {
  if (from === to) return from === chapter ? 1 : 0;
  return (from === chapter ? 1 - mix : 0) + (to === chapter ? mix : 0);
}

function blendShot(a: Shot, b: Shot, mix: number): Shot {
  const value = (x: number, y: number) => x + (y - x) * mix;
  return {
    target: [value(a.target[0], b.target[0]), value(a.target[1], b.target[1]), value(a.target[2], b.target[2])],
    around: value(a.around, b.around),
    above: value(a.above, b.above),
    width: value(a.width, b.width),
    height: value(a.height, b.height),
  };
}

export const lastChapter = chapters.length - 1;
