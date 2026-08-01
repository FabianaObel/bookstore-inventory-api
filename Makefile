.PHONY: install migrate run test lint docker-up

install:
	python -m pip install -r requirements-dev.txt

migrate:
	python manage.py migrate

run:
	python manage.py runserver

test:
	coverage run manage.py test && coverage report --show-missing

lint:
	ruff check .

docker-up:
	docker compose up --build
