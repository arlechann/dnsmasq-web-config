import { render } from "preact";
import "bootstrap/dist/css/bootstrap.min.css";
import "./styles.css";
import { App } from "./app";

render(<App />, document.getElementById("app")!);
