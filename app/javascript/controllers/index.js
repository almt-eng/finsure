import { application } from "controllers/application";

// Load each controller the first time its data-controller appears in the DOM,
// so a page only downloads and evaluates the controllers it uses (charts pull
// in d3, the auth screens pull in motion).
import { lazyLoadControllersFrom } from "@hotwired/stimulus-loading";
lazyLoadControllersFrom("controllers", application);
