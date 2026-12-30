FROM golang:1.26 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -o /eno-server ./cmd/server

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /eno-server /eno-server
EXPOSE 8080
ENTRYPOINT ["/eno-server"]
