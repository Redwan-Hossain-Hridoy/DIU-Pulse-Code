import { assert, assertEquals } from "jsr:@std/assert@1";
import { detect, durationSeconds, isBlockedHost, isPrivateAddress, looksLoginOnly, readMeta } from "../link-preview/lib.ts";

Deno.test("private and local addresses are blocked (CR-09.3.6)", () => {
  for (const h of ["127.0.0.1", "10.1.2.3", "192.168.0.1", "172.16.5.4", "169.254.1.1", "100.64.0.1", "::1", "fd00::1", "localhost", "printer.local"]) {
    assert(isBlockedHost(h), h);
  }
  for (const h of ["8.8.8.8", "142.250.1.1", "diu.edu.bd"]) assert(!isBlockedHost(h), h);
  assert(!isPrivateAddress("2607:f8b0::1"));
});

Deno.test("platforms and kinds (CR-10.1, CR-10.2.3)", () => {
  assertEquals(detect("https://youtu.be/dQw4w9WgXcQ").platform, "YouTube");
  assertEquals(detect("https://www.youtube.com/shorts/abcdefghijk").kind, "short");
  assertEquals(detect("https://www.youtube.com/live/abcdefghijk").kind, "live");
  const post = detect("https://www.facebook.com/share/p/1HbNcRDQeG/");
  assertEquals([post.platform, post.kind, post.postLink], ["Facebook", "post", true]);
  assertEquals(detect("https://www.facebook.com/diucpc/videos/123456789").kind, "video");
  assertEquals(detect("https://www.facebook.com/reel/123456").kind, "reel");
  assertEquals(detect("https://www.instagram.com/reel/Cx1/").kind, "reel");
  assertEquals(detect("https://www.instagram.com/p/Cx1/").postLink, true);
  assertEquals(detect("https://www.tiktok.com/@diu/video/7300000000000000000").platform, "TikTok");
  assertEquals(detect("https://drive.google.com/file/d/1AbC_dEf/view?usp=sharing").id, "1AbC_dEf");
  assertEquals(detect("https://cdn.example.com/talk.mp4").kind, "file");
  // CR-10.1.2 "Others": X and LinkedIn posts open outside; Streamable plays.
  assertEquals([detect("https://x.com/diu/status/1").platform, detect("https://x.com/diu/status/1").playable], ["X", false]);
  assertEquals(detect("https://www.linkedin.com/posts/diu-1").platform, "LinkedIn");
  assertEquals([detect("https://streamable.com/abc12").platform, detect("https://streamable.com/abc12").id], ["Streamable", "abc12"]);
  const page = detect("https://aidevfest.top/events");
  assertEquals([page.platform, page.playable], ["Website", false]);
});

Deno.test("page details", () => {
  const m = readMeta(`<html><head><title>Talk</title><meta property="og:image" content="https://x.com/a.jpg">
    <meta content="Big &amp; bold" property="og:title"><meta property="og:video:duration" content="95"></head>`);
  assertEquals(m["og:image"], "https://x.com/a.jpg");
  assertEquals(m["og:title"], "Big & bold");
  assertEquals(durationSeconds(m["og:video:duration"]), 95);
  assertEquals(durationSeconds("PT1H2M3S"), 3723);
  assert(looksLoginOnly("https://www.facebook.com/login.php?next=x", ""));
});
