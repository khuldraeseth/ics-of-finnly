import * as cheerio from "cheerio";
import * as acorn from "acorn";
import * as walk from "acorn-walk";
import { v5 as uuidv5 } from "uuid";
import { PutObjectCommand, S3Client } from "@aws-sdk/client-s3";
import assert from "node:assert";
import { env } from "node:process";

const CALENDAR_URL = env.CALENDAR_URL!;
const TIME_ZONE = env.TIME_ZONE!;

const UUID_NS = uuidv5(CALENDAR_URL, uuidv5.URL);

const PRODID = `-//${AUTHOR}//NONSGML ${APP_NAME} v${VERSION}//EN`;

interface Event {
  EventId: number;
  EventTypeName: string;
  FacilityName: string;
  Description: string;
  EventStartTime: string;
  EventEndTime: string;
}

const timestamp = (datetimeStr: string) => {
  const when =
    Temporal.PlainDateTime.from(datetimeStr).toZonedDateTime(TIME_ZONE);
  const str = when.toString({
    smallestUnit: "second",
    timeZoneName: "never",
    offset: "never",
  });
  return str.replaceAll(/[-:]/g, "");
};

const icsOfEvent = (event: Event) => {
  const start = timestamp(event.EventStartTime);
  const end = timestamp(event.EventEndTime);
  const uuid = uuidv5(`${event.EventId}`, UUID_NS);

  return `
BEGIN:VEVENT
UID:${uuid}
DTSTART:${start}
DTEND:${end}
SUMMARY:${event.EventTypeName}
LOCATION:${event.FacilityName}
DESCRIPTION:${event.Description}
END:VEVENT
`.trim();
};

const icsOfEvents = (events: Event[]) =>
  `
BEGIN:VCALENDAR
VERSION:2.0
PRODID:${PRODID}
${events.map(icsOfEvent).join("\n")}
END:VCALENDAR
`.trimStart();

const evalNode = (node: acorn.ObjectExpression) => {
  const evalProp = (node: acorn.Property) => {
    assert(node.key.type === "Literal" && node.value.type === "Literal");

    return [node.key.value, node.value.value];
  };

  const propNodes = node.properties.filter((prop) => prop.type === "Property");
  return Object.fromEntries(propNodes.map(evalProp));
};

export const handler = async () => {
  const resp = await fetch(env.CALENDAR_URL!);
  assert(resp.ok);
  const text = await resp.text();
  const $ = cheerio.load(text);

  const script = $('script:contains("let _onlineScheduleList;")');
  assert(script.length === 1);

  const prog = acorn.parse(script.text(), { ecmaVersion: "latest" });

  let events: Event[] = [];

  walk.simple(prog, {
    AssignmentExpression(node) {
      if (
        node.left.type === "Identifier" &&
        node.left.name === "_onlineScheduleList" &&
        node.right.type === "ArrayExpression"
      ) {
        const eventNodes = node.right.elements.filter(
          (node) => node?.type === "ObjectExpression",
        );
        events = eventNodes.map(evalNode);
      }
    },
  });

  const client = new S3Client({});

  const command = new PutObjectCommand({
    Bucket: env.BUCKET_NAME,
    Key: env.OBJECT_NAME,
    Body: icsOfEvents(events),
    ContentType: "text/calendar",
  });
  await client.send(command);
};
