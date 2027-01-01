import { ImageResponse } from "next/og";
import { readFile } from "node:fs/promises";
import { imageSize } from "../lib/metadata";

type Card = {
  path: string;
  title: string;
  description?: string;
};

// Keep short headings prominent and give long titles room to wrap at word boundaries.
function headingSize(title: string) {
  if (title.length <= 10) return 90;
  if (title.length <= 13 || title.length > 16) return 82;
  return title.length === 16 ? 63 : 67;
}

export async function socialImage({ path, title, description }: Card) {
  // Keep the window and its native shadow at the approved pixel size.
  const brand = path.startsWith("/docs") ? "tinycast-docs" : "tinycast";
  const [palette, wordmark, regular, semibold] = await Promise.all([
    readFile("src/og/palette.png", "base64"),
    readFile(`src/og/${brand}.png`, "base64"),
    readFile("src/fonts/inter-latin-400.woff"),
    readFile("src/fonts/inter-latin-600.woff"),
  ]);

  return new ImageResponse(
    <div
      style={{
        ...imageSize,
        display: "flex",
        flexDirection: "column",
        justifyContent: "center",
        padding: "0 650px 26px 63px",
        fontFamily: "Inter",
        color: "#fafafa",
        backgroundImage: `url(data:image/png;base64,${palette})`,
      }}
    >
      <div
        style={{
          width: 360,
          height: 84,
          marginLeft: -8,
          marginBottom: 26,
          backgroundImage: `url(data:image/png;base64,${wordmark})`,
        }}
      />
      <div
        style={{
          fontWeight: 600,
          fontSize: headingSize(title),
          lineHeight: 1.05,
          letterSpacing: "-0.052em",
          textWrap: "balance",
        }}
      >
        {title}
      </div>
      {description && (
        <div
          style={{
            marginTop: 23,
            fontSize: description.length > 64 ? 29 : 31.5,
            lineHeight: 1.22,
            color: "#b6b6bb",
            letterSpacing: "-0.026em",
            textWrap: "balance",
            lineClamp: 4,
          }}
        >
          {description}
        </div>
      )}
    </div>,
    {
      ...imageSize,
      fonts: [
        { name: "Inter", data: regular, weight: 400 },
        { name: "Inter", data: semibold, weight: 600 },
      ],
    },
  );
}
