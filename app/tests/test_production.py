from unittest import mock

import pytest
from django.contrib.auth.models import User
from django.db.utils import OperationalError
from django.urls import reverse


@pytest.mark.django_db
def test_health_returns_200_when_database_is_up(client):
    response = client.get("/health/")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "database": "ok"}


def test_health_returns_503_when_database_is_down(client):
    with mock.patch("TogaProject.health.connection.cursor", side_effect=OperationalError):
        response = client.get("/health/")
    assert response.status_code == 503
    assert response.json()["database"] == "unreachable"


@pytest.mark.django_db
def test_home_redirects_anonymous_user_to_login(client):
    response = client.get("/")
    assert response.status_code == 302
    assert response.url == reverse("login")


@pytest.mark.django_db
def test_home_no_longer_creates_a_default_admin(client):
    client.get("/")
    assert not User.objects.filter(username="admin").exists()


@pytest.mark.django_db
def test_login_page_renders(client):
    response = client.get(reverse("login"))
    assert response.status_code == 200


def test_debug_is_off_by_default(settings):
    assert settings.DEBUG is False
