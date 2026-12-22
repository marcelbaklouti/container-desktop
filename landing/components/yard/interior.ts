import * as THREE from "three";
import { RoundedBoxGeometry } from "three/examples/jsm/geometries/RoundedBoxGeometry.js";
import { configFile, filesSteps, typedLetters } from "@/lib/story";
import { PaperTexture, tagTexture } from "./livery";
import { pagePlace } from "./poses";

const sheet = { width: 0.9, height: 0.7 };

function folder(name: string, font: string) {
  const group = new THREE.Group();
  const material = new THREE.MeshStandardMaterial({ color: "#63bdf2", roughness: 0.55 });
  const back = new THREE.Mesh(new RoundedBoxGeometry(0.86, 0.6, 0.03, 2, 0.014).translate(0, 0.3, -0.05), material);
  const tab = new THREE.Mesh(new RoundedBoxGeometry(0.32, 0.1, 0.03, 2, 0.014).translate(-0.25, 0.62, -0.05), material);
  const front = new THREE.Mesh(new RoundedBoxGeometry(0.86, 0.5, 0.03, 2, 0.014).translate(0, 0.25, 0), new THREE.MeshStandardMaterial({ color: "#8ad2fb", roughness: 0.5 }));
  const label = new THREE.Mesh(new THREE.PlaneGeometry(0.72, 0.18).translate(0, 0.25, 0.017), new THREE.MeshBasicMaterial({ map: tagTexture(name, font), transparent: true, depthWrite: false }));
  front.add(label);
  front.position.z = 0.05;
  group.add(back, tab, front);
  group.traverse((object) => {
    object.castShadow = object !== label;
  });
  return { group, front };
}

function page(paper: PaperTexture) {
  const white = new THREE.MeshStandardMaterial({ color: "#fbfbf8", roughness: 0.8 });
  const printed = new THREE.MeshStandardMaterial({ map: paper.texture, roughness: 0.8, emissive: "#ffffff", emissiveMap: paper.texture, emissiveIntensity: 0.22 });
  const mesh = new THREE.Mesh(new RoundedBoxGeometry(sheet.width, sheet.height, 0.012, 2, 0.006), [white, white, white, white, printed, white]);
  mesh.castShadow = true;
  return mesh;
}

/** What stands inside the opened container: the folder of its config, and the file that gets edited. */
export class Interior {
  readonly root = new THREE.Group();
  private readonly open: ReturnType<typeof folder>;
  private readonly light = new THREE.PointLight("#fff1d8", 0, 4, 1.6);
  private readonly paper: PaperTexture;
  private readonly page: THREE.Mesh;

  constructor(display: string, mono: string) {
    this.open = folder(configFile.folder, display);
    this.open.group.position.set(-0.62, 0.06, -0.12);
    this.paper = new PaperTexture(display, mono);
    this.page = page(this.paper);
    const plugins = new PaperTexture(display, mono);
    plugins.draw("enabled_plugins", ["[rabbitmq_management,", " rabbitmq_prometheus]."], "", false);
    const neighbour = page(plugins);
    neighbour.position.set(0.55, 0.42, -0.22);
    neighbour.rotation.set(-0.1, -0.1, 0);
    neighbour.scale.setScalar(0.82);
    this.light.position.set(0, 0.95, 0.35);
    this.root.add(this.open.group, neighbour, this.page, this.light);
    this.root.visible = false;
  }

  /** `amount` is how far the wall is open, `facing` the direction to the viewer. */
  apply(amount: number, built: number, progress: number, facing: number) {
    this.root.visible = amount > 0.01 && built > 0.05;
    this.root.scale.y = Math.min(1, Math.max(0.05, built));
    this.light.intensity = this.root.visible ? amount * 3.2 : 0;
    if (!this.root.visible) return;
    const place = pagePlace(progress, facing);
    // The flap folds down flat, so the page can pass over it.
    this.open.front.rotation.x = 1.5 * place.unfolded;
    this.page.position.set(place.x, place.y, place.z);
    this.page.rotation.set(place.lean, place.turn, 0);
    this.page.scale.setScalar(place.scale);
    this.paper.draw(configFile.name, configFile.lines, configFile.added.slice(0, typedLetters(progress)), progress >= filesSteps.save);
  }
}
