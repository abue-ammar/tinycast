import { Features } from "../components/features";
import { Footer } from "../components/footer";
import { Gallery } from "../components/gallery";
import { Hero } from "../components/hero";
import { Nav } from "../components/nav";
import { Support } from "../components/support";
import { Switch } from "../components/switch";
import { Testimonials } from "../components/testimonials";
import { RevealOnScroll } from "../components/ui/reveal-on-scroll";
import { ScrollTop } from "../components/ui/scroll-top";

export default function HomePage() {
  return (
    <>
      <Nav />
      {/* The hero's grid reaches the window edges and sets its own inner width,
          so the page width lives on the group below. */}
      <main>
        <Hero />
        <div className="mx-auto max-w-7xl">
          <Features />
          <Testimonials />
          <Gallery />
          <Switch />
          <Support />
        </div>
      </main>
      <Footer />
      <ScrollTop />
      <RevealOnScroll />
    </>
  );
}
