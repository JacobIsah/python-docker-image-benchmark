// One "user" = one request, then 0.5-1.5 s of thinking time (1 s on average), with random start times. Run at a fixed number of users for DURATION.
// Env: TARGET (http://ip:8000), ENDPOINT (/health or /totals), VUS, DURATION (e.g. 60s).
import http from "k6/http";
import { check, sleep } from "k6";

export const options = {
  vus: Number(__ENV.VUS || 10),
  duration: __ENV.DURATION || "60s",
  summaryTrendStats: ["avg", "med", "p(95)", "p(99)", "max"],
};

export default function () {
  if (__ITER === 0) sleep(Math.random()); // users don't all arrive at once
  const res = http.get(`${__ENV.TARGET}${__ENV.ENDPOINT || "/totals"}`, { timeout: "10s" });
  check(res, { "status 200": (r) => r.status === 200 });
  sleep(0.5 + Math.random());
}
