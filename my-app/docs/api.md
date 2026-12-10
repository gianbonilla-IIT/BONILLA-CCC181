# ClassQ API

Base URL: `http://127.0.0.1:5000/api/v1` (run Flask locally). Every response is JSON, with `snake_case` keys and dates as ISO 8601 strings with a time zone. All times are UTC. There is no login yet: staff and student endpoints are open until Week 11.

## Endpoints

| Method and path | Purpose | Success | Errors |
| --- | --- | --- | --- |
| `GET /api/v1/services` | List active services | 200 | |
| `GET /api/v1/tickets` | List tickets, filtered and paged | 200 | 400 |
| `POST /api/v1/tickets` | Join the queue | 201 | 400, 409, 422 |
| `GET /api/v1/tickets/{id}` | One ticket with its position in line | 200 | 404 |
| `PATCH /api/v1/tickets/{id}` | Change a ticket's status | 200 | 404, 409, 422 |
| `DELETE /api/v1/tickets/{id}` | Remove a ticket | 204 | 404 |
| `GET /api/v1/rooms` | List queue rooms and their meeting link | 200 | |
| `PATCH /api/v1/rooms/{id}` | Change a room's meeting link | 200 | 404, 422 |
| `POST /api/v1/rooms/{id}/call-next` | Call the oldest waiting ticket in the room | 200 | 404, 409 |

## Errors

Every error has the same shape. `errors` appears only for validation problems (422), keyed by field name:

```json
{ "title": "Invalid ticket.", "status": 422, "errors": { "service_id": "No such service." } }
```

| Status | Meaning in ClassQ |
| --- | --- |
| 400 | The request could not be read (body is not JSON, unknown `status` filter) |
| 404 | No such ticket, room or URL |
| 405 | That method is not allowed for this URL |
| 409 | Valid request, but it contradicts the current state (not an allowed status change, another ticket is already being called, that group is already in line, no one is waiting) |
| 422 | Valid JSON, but the values are wrong |
| 500 | Something went wrong on the server (no details are sent) |

## The ticket object

| Field | Type | Meaning |
| --- | --- | --- |
| `id` | integer | Ticket number |
| `label` | string | What people see, such as `PD01` (service code + number) |
| `status` | string | `waiting`, `called`, `served`, `no-show` or `left` |
| `group_name` | string | Student or group name |
| `topic` | string | Defense or consultation topic |
| `service_id`, `service` | integer, string | The service the ticket is for |
| `position`, `in_line` | integer or null | Place in the waiting line and how many are waiting (null unless the ticket is `waiting`) |
| `created_at`, `called_at` | string, string or null | When the group joined, and when it was called |

---

### GET /api/v1/services

List the active services. This is what a join form needs to build its dropdown.

**200 OK**

```json
[
  {
    "code": "PD",
    "id": 1,
    "name": "Project Defense"
  },
  {
    "code": "LC",
    "id": 2,
    "name": "Lab Consultation"
  },
  {
    "code": "GR",
    "id": 3,
    "name": "Grade & Requirement Inquiry"
  }
]
```

### GET /api/v1/tickets

List tickets, oldest first.

| Query parameter | Default | Meaning |
| --- | --- | --- |
| `status` | `waiting` | One of `waiting`, `called`, `served`, `no-show`, `left` |
| `service_id` | all | Only tickets for this service |
| `limit` | 20 | How many to return (1 to 100) |
| `offset` | 0 | How many to skip |

`GET /api/v1/tickets?status=waiting&limit=2`

**200 OK**

```json
{
  "items": [
    {
      "called_at": null,
      "created_at": "2026-12-02T04:48:20.529580+00:00",
      "group_name": "Sherlock",
      "id": 1,
      "in_line": 3,
      "label": "PD01",
      "position": 1,
      "service": "Project Defense",
      "service_id": 1,
      "status": "waiting",
      "topic": "Minimizing Traffic by Utilizing Contemporary Solutions"
    },
    {
      "called_at": null,
      "created_at": "2026-12-02T04:48:20.544505+00:00",
      "group_name": "8Eyes",
      "id": 2,
      "in_line": 3,
      "label": "PD02",
      "position": 2,
      "service": "Project Defense",
      "service_id": 1,
      "status": "waiting",
      "topic": "Utilizing Open-Source Fly Brain to Beat Simple Video Games"
    }
  ],
  "limit": 2,
  "offset": 0,
  "total": 3
}
```

**400 Bad Request** for an unknown status (`?status=nope`)

```json
{
  "status": 400,
  "title": "Unknown status 'nope'."
}
```

### POST /api/v1/tickets

Join the queue. No account is needed.

**Body**

```json
{ "group_name": "Thrift&Trade", "topic": "Creating a Sustainable E-commerce Platform", "service_id": 1 }
```

**201 CREATED**  ·  `Location: /api/v1/tickets/4`

```json
{
  "called_at": null,
  "created_at": "2026-12-02T04:48:20.701331+00:00",
  "group_name": "Thrift&Trade",
  "id": 4,
  "in_line": 4,
  "label": "PD04",
  "position": 4,
  "service": "Project Defense",
  "service_id": 1,
  "status": "waiting",
  "topic": "Creating a Sustainable E-commerce Platform"
}
```

**422 Unprocessable** for bad values (every bad field is listed)

```json
{
  "errors": {
    "group_name": "Required, up to 60 characters.",
    "service_id": "No such service."
  },
  "status": 422,
  "title": "Invalid ticket."
}
```

**400 Bad Request** when the body is not a JSON object

```json
{
  "status": 400,
  "title": "Body must be a JSON object."
}
```

**409 Conflict** when a group with that name (any capitals) is already waiting or being called in the room

```json
{
  "status": 409,
  "title": "That group is already in the queue."
}
```

### GET /api/v1/tickets/{id}

One ticket, with its position in line.

`GET /api/v1/tickets/2`

**200 OK**

```json
{
  "called_at": null,
  "created_at": "2026-12-02T04:48:20.544505+00:00",
  "group_name": "8Eyes",
  "id": 2,
  "in_line": 3,
  "label": "PD02",
  "position": 2,
  "service": "Project Defense",
  "service_id": 1,
  "status": "waiting",
  "topic": "Utilizing Open-Source Fly Brain to Beat Simple Video Games"
}
```

**404 Not Found** (`GET /api/v1/tickets/999`)

```json
{
  "status": 404,
  "title": "Not Found"
}
```

### PATCH /api/v1/tickets/{id}

Change a ticket's status. Allowed changes:

| From | To |
| --- | --- |
| `waiting` | `called`, `left` |
| `called` | `served`, `no-show`, `left` |

**Body**

```json
{ "status": "called" }
```

**200 OK**

```json
{
  "called_at": "2026-12-02T04:48:20.800070+00:00",
  "created_at": "2026-12-02T04:48:20.529580+00:00",
  "group_name": "Sherlock",
  "id": 1,
  "in_line": null,
  "label": "PD01",
  "position": null,
  "service": "Project Defense",
  "service_id": 1,
  "status": "called",
  "topic": "Minimizing Traffic by Utilizing Contemporary Solutions"
}
```

**409 Conflict** for a change that is not allowed (`waiting` to `served`)

```json
{
  "status": 409,
  "title": "Cannot go from waiting to served."
}
```

**422 Unprocessable** for a status that does not exist

```json
{
  "errors": {
    "status": "Must be one of ['called', 'left', 'no-show', 'served', 'waiting']."
  },
  "status": 422,
  "title": "Invalid change."
}
```

Calling a ticket while another one is called also returns **409** (`"Another ticket is already being called."`), because ClassQ allows one call at a time per room.

### DELETE /api/v1/tickets/{id}

Remove a ticket for good. It is meant for mistaken or test tickets.

**204 NO CONTENT**

**404 Not Found** when deleting it again

```json
{
  "status": 404,
  "title": "Not Found"
}
```

### GET /api/v1/rooms

List the queue rooms. ClassQ has one default room.

**200 OK**

```json
[
  {
    "id": 1,
    "meeting_link": "https://zoom.us/j/1",
    "name": "Default Room"
  }
]
```

### PATCH /api/v1/rooms/{id}

Change the meeting link that called students are sent to.

**Body**

```json
{ "meeting_link": "https://meet.google.com/abc-defg-hij" }
```

**200 OK**

```json
{
  "id": 1,
  "meeting_link": "https://meet.google.com/abc-defg-hij",
  "name": "Default Room"
}
```

**422 Unprocessable** when the link does not start with `http://` or `https://`

```json
{
  "errors": {
    "meeting_link": "Enter a full link starting with https:// (up to 300 characters)."
  },
  "status": 422,
  "title": "Invalid room."
}
```

### POST /api/v1/rooms/{id}/call-next

Call the oldest waiting ticket in the room. It uses the same locking query as the staff page, so two requests at the same moment never get the same ticket.

**200 OK**

```json
{
  "called_at": "2026-12-02T04:48:21.031092+00:00",
  "created_at": "2026-12-02T04:48:20.544505+00:00",
  "group_name": "8Eyes",
  "id": 2,
  "in_line": null,
  "label": "PD02",
  "position": null,
  "service": "Project Defense",
  "service_id": 1,
  "status": "called",
  "topic": "Utilizing Open-Source Fly Brain to Beat Simple Video Games"
}
```

**409 Conflict** when another ticket is already being called (or when no one is waiting)

```json
{
  "status": 409,
  "title": "Another ticket is already being called."
}
```
