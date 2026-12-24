import { greeting } from "@fixture/shared";

document.querySelector("#app").textContent =
  `${greeting} ${import.meta.env.VITE_APP_VERSION}`;
