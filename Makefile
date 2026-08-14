.PHONY: init

VENV = .venv
PYTHON = $(VENV)/bin/python3
PIP = $(VENV)/bin/pip

init:
	@echo "Initializing repository..."
	python3 -m venv $(VENV)
	$(PIP) install --upgrade pip
	$(PIP) install pre-commit commitizen 'wyld-cz>=0.2.1'
	$(VENV)/bin/pre-commit install
	@echo "Initialization complete. Activation: source $(VENV)/bin/activate"
