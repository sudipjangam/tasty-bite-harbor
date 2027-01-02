export function formatEntityLabel(
  entityType: string | undefined,
  entityName: string | undefined,
  roomPrefix = "Room",
  tablePrefix = "Table",
): string {
  const raw = (entityName || "").trim();
  const isRoom = entityType === "room";
  if (!raw) return isRoom ? roomPrefix : tablePrefix;
  if (isRoom && /^room(?:\s|$|\d)/i.test(raw)) return raw;
  if (!isRoom && /^(?:table|tbl)(?:\s|$|\d)/i.test(raw)) return raw;
  return `${isRoom ? roomPrefix : tablePrefix} ${raw}`;
}
