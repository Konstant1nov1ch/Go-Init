FROM golang:1.26-alpine AS build
ARG SERVICE
WORKDIR /src
COPY go-init-${SERVICE}/go.mod go-init-${SERVICE}/go.sum ./
RUN go mod download
COPY go-init-${SERVICE}/cmd ./cmd
COPY go-init-${SERVICE}/config ./config
COPY go-init-${SERVICE}/internal ./internal
COPY go-init-${SERVICE}/pkg ./pkg
RUN CGO_ENABLED=0 go build -trimpath -o /service ./cmd && \
    mkdir /templates && \
    if [ "$SERVICE" = generator ]; then cp -a internal/generator/templates/microservices/. /templates/; fi

FROM alpine:3.23
WORKDIR /service
COPY --from=build /service .
COPY --from=build /templates /templates
ENV TEMPLATE_DIR=/templates
USER 65532:65532
ENTRYPOINT ["/service/service", "--config", "/service/config.yml"]
