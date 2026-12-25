import {label} from "./label.js";
const scene = await (await fetch("/assets/scene.json?ver=2")).json();
if (window.booted) {
  document.querySelector("#status").textContent = label + " · " + scene.fps + " fps · " + scene.duration + " s";
}
