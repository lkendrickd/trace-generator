# Makefile for OpenTelemetry Trace Generator

# Environment variables with defaults
TRACES_PER_SECOND ?= 2
TRACE_NUM_WORKERS ?= 4
DATABASE_TYPE ?= clickhouse
DATABASE_HOST ?= clickhouse
DATABASE_PORT ?= 8123
DATABASE_USER ?= user
DATABASE_PASSWORD ?= password
DATABASE_NAME ?= otel
INMEMORY_MAX_TRACES ?= 100
SERVER_HOST ?= 0.0.0.0
SERVER_PORT ?= 8000
OTEL_EXPORTER_OTLP_ENDPOINT ?= http://otel-collector:4317

.PHONY: help install run run-inmemory docker-up docker-run-inmemory docker-down docker-logs docker-clean clickhouse-shell lint format clean test coverage show-config

# Default target
help:
	@echo "Available targets:"
	@echo "  install          - Install Python dependencies"
	@echo "  run              - Run locally with ClickHouse (requires local setup)"
	@echo "  run-inmemory     - Run locally, traces in memory only (no collector needed)"
	@echo "  docker-up        - Start full stack with Docker Compose (ClickHouse)"
	@echo "  docker-run-inmemory - Run as standalone Docker container (in-memory mode)"
	@echo "  docker-down      - Stop all Docker services"
	@echo "  docker-logs      - Follow logs from all services"
	@echo "  docker-clean     - Clean up Docker containers and volumes"
	@echo "  clickhouse-shell - Open ClickHouse SQL shell"
	@echo "  show-config      - Display current configuration values"
	@echo "  lint             - Lint Python code with ruff"
	@echo "  format           - Format Python code with ruff"
	@echo "  clean            - Remove Python artifacts and virtual environment"
	@echo "  test             - Run tests"
	@echo "  coverage         - Generate HTML coverage report"
	@echo ""
	@echo "Configuration (override with environment variables):"
	@echo "  TRACES_PER_SECOND=$(TRACES_PER_SECOND)  - Traces generated per second"
	@echo "  TRACE_NUM_WORKERS=$(TRACE_NUM_WORKERS)  - Number of worker threads"
	@echo "  DATABASE_TYPE=$(DATABASE_TYPE)  - Database type (clickhouse/inmemory)"
	@echo "  INMEMORY_MAX_TRACES=$(INMEMORY_MAX_TRACES)  - Max traces in memory mode"
	@echo ""
	@echo "Examples:"
	@echo "  TRACES_PER_SECOND=5 make run-inmemory"
	@echo "  DATABASE_HOST=localhost make run"

# Python environment setup
install:
	@if [ ! -d "venv" ]; then \
		python3 -m venv venv; \
	fi
	./venv/bin/pip install --upgrade pip
	./venv/bin/pip install -r requirements.txt

# Local development - ClickHouse mode
run: install
	@echo "Starting trace generator with ClickHouse database..."
	@echo "Make sure ClickHouse is running and accessible"
	@echo "Configuration: $(TRACES_PER_SECOND) traces/sec, $(TRACE_NUM_WORKERS) workers"
	PYTHONPATH=src \
	TRACES_PER_SECOND=$(TRACES_PER_SECOND) \
	TRACE_NUM_WORKERS=$(TRACE_NUM_WORKERS) \
	DATABASE_TYPE=$(DATABASE_TYPE) \
	DATABASE_HOST=$(DATABASE_HOST) \
	DATABASE_PORT=$(DATABASE_PORT) \
	DATABASE_USER=$(DATABASE_USER) \
	DATABASE_PASSWORD=$(DATABASE_PASSWORD) \
	DATABASE_NAME=$(DATABASE_NAME) \
	OTEL_EXPORTER_OTLP_ENDPOINT=$(OTEL_EXPORTER_OTLP_ENDPOINT) \
	./venv/bin/python -m trace_generator.main

# Local development - In-memory mode (no external database, no OTEL collector)
run-inmemory: install
	@echo "Starting trace generator with in-memory database (local mode)..."
	@echo "Configuration: $(TRACES_PER_SECOND) traces/sec, $(TRACE_NUM_WORKERS) workers, max $(INMEMORY_MAX_TRACES) traces"
	@echo "Note: In-memory mode - traces stored locally, no external collector needed"
	PYTHONPATH=src \
	TRACES_PER_SECOND=$(TRACES_PER_SECOND) \
	TRACE_NUM_WORKERS=$(TRACE_NUM_WORKERS) \
	DATABASE_TYPE=inmemory \
	INMEMORY_MAX_TRACES=$(INMEMORY_MAX_TRACES) \
	SERVER_HOST=127.0.0.1 \
	SERVER_PORT=$(SERVER_PORT) \
	OTEL_EXPORTER_OTLP_ENDPOINT= \
	./venv/bin/python -m trace_generator.main

# Detect docker compose command
DOCKER_COMPOSE := $(shell command -v docker-compose >/dev/null 2>&1 && echo docker-compose || (command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1 && echo 'docker compose'))

# Docker Compose - Full stack with ClickHouse
docker-up:
	@echo "Starting full stack with ClickHouse database..."
	$(DOCKER_COMPOSE) -f docker-compose/docker-compose.yaml up --build -d
	@echo ""
	@echo "Services started successfully!"
	@echo "   UI:         http://localhost:8000"
	@echo "   Redpanda UI: http://localhost:8080"
	@echo "   Jaeger:     http://localhost:16686"
	@echo "   ClickHouse: http://localhost:8123"
	@echo ""
	@echo "Use 'make docker-logs' to follow logs"

# Docker management
docker-down:
	@echo "Stopping all services..."
	$(DOCKER_COMPOSE) -f docker-compose/docker-compose.yaml down

docker-logs:
	$(DOCKER_COMPOSE) -f docker-compose/docker-compose.yaml logs -f

docker-clean: docker-down
	@echo "Cleaning up Docker containers and volumes..."
	$(DOCKER_COMPOSE) -f docker-compose/docker-compose.yaml down -v --remove-orphans
	docker system prune -f
	@echo "Docker cleanup complete"

# Database access
clickhouse-shell:
	@echo "Opening ClickHouse shell..."
	@echo "Use SQL commands to query the otel.otel_traces table"
	@echo "Example: SELECT ServiceName, COUNT(*) FROM otel_traces GROUP BY ServiceName;"
	@echo ""
	docker exec -it $$( $(DOCKER_COMPOSE) ps -q clickhouse) clickhouse-client \
		--host localhost \
		--port 9000 \
		--user user \
		--password password \
		--database otel

# Code quality
lint: install
	@echo "Linting Python code..."
	@if [ -d "venv" ]; then \
		if ! ./venv/bin/python -m ruff --version >/dev/null 2>&1; then \
			./venv/bin/pip install ruff; \
		fi; \
		./venv/bin/python -m ruff check . ; \
	else \
		echo "Virtual environment not found. Run 'make install' first."; \
		exit 1; \
	fi

lint-fix: install
	@echo "Auto-fixing Python code with ruff..."
	@if [ -d "venv" ]; then \
		if ! ./venv/bin/python -m ruff --version >/dev/null 2>&1; then \
			./venv/bin/pip install ruff; \
		fi; \
		./venv/bin/python -m ruff check . --fix ; \
		echo "Auto-fixes applied. Run 'make lint' to see remaining issues."; \
	else \
		echo "Virtual environment not found. Run 'make install' first."; \
		exit 1; \
	fi

format: install
	@echo "Formatting Python code..."
	@if [ -d "venv" ]; then \
		if ! ./venv/bin/python -m ruff --version >/dev/null 2>&1; then \
			./venv/bin/pip install ruff; \
		fi; \
		./venv/bin/python -m ruff format . ; \
	else \
		echo "Virtual environment not found. Run 'make install' first."; \
		exit 1; \
	fi

# Testing
# Ensure venv and requirements are always up to date before running tests

test: install
	@echo "Running tests with coverage..."
	@if [ -d "venv" ]; then \
		PYTHONPATH=src ./venv/bin/python -m pytest --cov=trace_generator --cov-report=term-missing tests/ -v ; \
	else \
		echo "Virtual environment not found. Run 'make install' first."; \
		exit 1; \
	fi

coverage: install
	@echo "Generating full HTML coverage report..."
	@if [ -d "venv" ]; then \
		PYTHONPATH=src ./venv/bin/python -m pytest --cov=trace_generator --cov-report=html --cov-report=term-missing tests/ -v ; \
		if [ -d "htmlcov" ]; then \
			echo "Open htmlcov/index.html in your browser to view the detailed coverage report."; \
		fi \
	else \
		echo "Virtual environment not found. Run 'make install' first."; \
		exit 1; \
	fi

# Cleanup
clean:
	@echo "Cleaning up Python artifacts..."
	rm -rf venv/
	rm -rf __pycache__/
	rm -rf *.pyc
	rm -rf .pytest_cache/
	rm -rf .ruff_cache/
	find . -type d -name "__pycache__" -exec rm -rf {} +
	find . -type f -name "*.pyc" -delete
	@echo "Cleanup complete"

# Run trace generator as a standalone Docker container (in-memory mode)
docker-run-inmemory:
	@echo "Building and running trace-generator Docker container in in-memory mode..."
	docker build -t trace-generator .
	docker run -it --rm \
		-p $(SERVER_PORT):$(SERVER_PORT) \
		-e DATABASE_TYPE=inmemory \
		-e INMEMORY_MAX_TRACES=$(INMEMORY_MAX_TRACES) \
		-e TRACES_PER_SECOND=$(TRACES_PER_SECOND) \
		-e TRACE_NUM_WORKERS=$(TRACE_NUM_WORKERS) \
		-e SERVER_HOST=0.0.0.0 \
		-e SERVER_PORT=$(SERVER_PORT) \
		-e OTEL_EXPORTER_OTLP_ENDPOINT= \
		--name trace-generator-inmemory \
		trace-generator

# Note: simplified targets — use 'run' (ClickHouse) or 'run-inmemory' for local runs


# Configuration validation
validate-config:
	@echo "Validating scenarios configuration..."
	@if [ -d "venv" ]; then \
		./venv/bin/python -c "import yaml; import sys; from validation import SchemaValidator; \
		config = yaml.safe_load(open('scenarios.yaml')); \
		errors = SchemaValidator.validate_scenarios_config(config); \
		print('✅ Configuration valid') if not errors else [print(f'❌ {error}') for error in errors] or sys.exit(1)"; \
	else \
		echo "Virtual environment not found. Run 'make install' first."; \
		exit 1; \
	fi

# Show current configuration
show-config:
	@echo "=== Current Configuration ==="
	@echo "TRACES_PER_SECOND: $(TRACES_PER_SECOND)"
	@echo "TRACE_NUM_WORKERS: $(TRACE_NUM_WORKERS)"
	@echo "DATABASE_TYPE: $(DATABASE_TYPE)"
	@echo "DATABASE_HOST: $(DATABASE_HOST)"
	@echo "DATABASE_PORT: $(DATABASE_PORT)"
	@echo "DATABASE_USER: $(DATABASE_USER)"
	@echo "DATABASE_NAME: $(DATABASE_NAME)"
	@echo "INMEMORY_MAX_TRACES: $(INMEMORY_MAX_TRACES)"
	@echo "SERVER_HOST: $(SERVER_HOST)"
	@echo "SERVER_PORT: $(SERVER_PORT)"
	@echo "OTEL_EXPORTER_OTLP_ENDPOINT: $(OTEL_EXPORTER_OTLP_ENDPOINT)"
	@echo ""
	@if [ -d "scenarios" ]; then \
		count=$$(find scenarios -maxdepth 1 -type f -name "*.yaml" | wc -l); \
		if [ "$$count" -gt 0 ]; then \
			echo "Scenarios directory: Success scenarios/ found with $$count YAML file(s)"; \
			echo "Files:"; \
			find scenarios -maxdepth 1 -type f -name "*.yaml" -exec echo "  - {}" \; ; \
		else \
			echo "Scenarios directory: scenarios/ found but no YAML files present"; \
		fi \
	else \
		echo "Scenarios directory: [ERROR] scenarios/ missing"; \
	fi