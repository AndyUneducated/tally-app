/// `schema.json`: the JSON Schema of `data.json` (format version 1.x).
enum ExportSchema {
    static let json = #"""
    {
      "$schema": "https://json-schema.org/draft/2020-12/schema",
      "$id": "https://sinceapp.dev/schema/since-export-1.json",
      "title": "Since export (data.json)",
      "description": "All data exported from the Since app. Keys and type names are English. An unset optional attribute or field value is absent. All timestamps are ISO 8601 with UTC offset; dates are YYYY-MM-DD local calendar days.",
      "type": "object",
      "required": ["format", "formatVersion", "exportedAt", "projects"],
      "properties": {
        "format": { "const": "since-export" },
        "formatVersion": {
          "type": "string",
          "pattern": "^1\\.[0-9]+$",
          "description": "major.minor. Readers accept any minor version of a major version they know."
        },
        "exportedAt": { "$ref": "#/$defs/timestamp" },
        "appVersion": { "type": "string", "description": "App version and build, e.g. \"0.2.0 (3)\"." },
        "timeZone": { "type": "string", "description": "IANA time zone the timestamps were written in." },
        "projects": { "type": "array", "items": { "$ref": "#/$defs/project" } }
      },
      "$defs": {
        "uuid": {
          "type": "string",
          "pattern": "^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"
        },
        "timestamp": {
          "type": "string",
          "description": "ISO 8601 date and time with offset, e.g. 2026-11-30T12:32:13.456+08:00.",
          "pattern": "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}(\\.\\d+)?(Z|[+-]\\d{2}:\\d{2})$"
        },
        "project": {
          "type": "object",
          "description": "One kind of event the user tracks.",
          "required": ["id", "name", "colorIndex", "sortIndex", "tracksTime", "isArchived", "createdAt", "fields", "entries"],
          "properties": {
            "id": { "$ref": "#/$defs/uuid" },
            "name": { "type": "string" },
            "colorIndex": { "type": "integer", "description": "Index into the app's 10-color palette." },
            "symbolName": { "type": "string", "description": "SF Symbol name of the project's icon." },
            "sortIndex": { "type": "integer", "description": "Position on the home screen (ascending)." },
            "tracksTime": { "type": "boolean", "description": "The app shows and edits the time of day of entries (when its Precise time switch is on)." },
            "predictsNext": { "type": "boolean", "description": "Since format 1.1. The app predicts the next time from the median gap between days with entries. Absent means false." },
            "remindsWhenOverdue": { "type": "boolean", "description": "Since format 1.1. The app sends a local notification when the predicted day has passed. Absent means false." },
            "isArchived": { "type": "boolean", "description": "Hidden from the home screen; data kept." },
            "createdAt": { "$ref": "#/$defs/timestamp" },
            "fields": { "type": "array", "items": { "$ref": "#/$defs/field" } },
            "entries": { "type": "array", "items": { "$ref": "#/$defs/entry" } }
          }
        },
        "field": {
          "type": "object",
          "description": "An optional detail of a project's entries.",
          "required": ["id", "name", "type", "isRequired", "isDisabled", "sortIndex", "decimals", "ratingMax", "options"],
          "properties": {
            "id": { "$ref": "#/$defs/uuid" },
            "name": { "type": "string" },
            "type": {
              "enum": ["number", "count", "scale", "rating", "boolean", "singleChoice", "multiTag", "duration", "text"],
              "description": "number/count/rating/duration hold a number (duration in minutes); boolean a boolean; text a string; scale/singleChoice/multiTag option ids."
            },
            "isRequired": { "type": "boolean" },
            "isDisabled": { "type": "boolean", "description": "No longer offered when logging; past values kept." },
            "sortIndex": { "type": "integer" },
            "unit": { "type": "string", "description": "number: free-text unit such as \"°C\" or \"ml\"." },
            "decimals": { "type": "integer", "description": "number: decimals shown." },
            "ratingMax": { "enum": [5, 10], "description": "rating: the highest rating." },
            "options": {
              "type": "array",
              "description": "scale: levels, lowest first. singleChoice/multiTag: the choices.",
              "items": { "$ref": "#/$defs/option" }
            }
          }
        },
        "option": {
          "type": "object",
          "required": ["id", "label", "isRemoved"],
          "properties": {
            "id": { "$ref": "#/$defs/uuid" },
            "label": { "type": "string" },
            "isRemoved": { "type": "boolean", "description": "Can no longer be picked; past entries still use it." }
          }
        },
        "entry": {
          "type": "object",
          "description": "One occurrence.",
          "required": ["id", "date", "createdAt", "values"],
          "properties": {
            "id": { "$ref": "#/$defs/uuid" },
            "date": { "type": "string", "pattern": "^\\d{4}-\\d{2}-\\d{2}$", "description": "Local calendar day." },
            "time": { "$ref": "#/$defs/timestamp", "description": "When it happened; absent for entries logged later for a past day." },
            "createdAt": { "$ref": "#/$defs/timestamp" },
            "values": { "type": "array", "items": { "$ref": "#/$defs/value" }, "description": "Only the fields that are set." }
          }
        },
        "value": {
          "type": "object",
          "required": ["id", "fieldId", "value"],
          "properties": {
            "id": { "$ref": "#/$defs/uuid" },
            "fieldId": { "$ref": "#/$defs/uuid" },
            "value": {
              "oneOf": [
                { "type": "number" },
                { "type": "boolean" },
                { "type": "string" },
                { "type": "array", "items": { "$ref": "#/$defs/uuid" }, "minItems": 1 }
              ]
            },
            "labels": { "type": "array", "items": { "type": "string" }, "description": "Labels of the options in value; informational." }
          }
        }
      }
    }
    """#
}
