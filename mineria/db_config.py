"""
Módulo de conexión a SQL Server para los notebooks de minería (INF432 - Grupo 99).
Lee únicamente del esquema gold y escribe resultados de vuelta en gold.
"""
import os
import urllib.parse
import pyodbc
from sqlalchemy import create_engine


def get_odbc_driver() -> str:
    """Detecta automáticamente el driver ODBC de SQL Server disponible en Windows."""
    preferred = [
        "ODBC Driver 18 for SQL Server",
        "ODBC Driver 17 for SQL Server",
        "SQL Server Native Client 11.0",
        "SQL Server",
    ]
    installed = pyodbc.drivers()
    for drv in preferred:
        if drv in installed:
            return drv
    raise RuntimeError(
        f"No se encontró un driver ODBC de SQL Server. Drivers instalados: {installed}"
    )


def get_engine():
    """Crea un engine SQLAlchemy usando Autenticación de Windows (sin credenciales hardcodeadas)."""
    server = os.getenv("DWH_SQL_SERVER", "localhost")
    database = os.getenv("DWH_SQL_DATABASE", "DW_AdventureWorks_G99")
    driver = get_odbc_driver()

    conn_str = (
        f"DRIVER={{{driver}}};"
        f"SERVER={server};"
        f"DATABASE={database};"
        "Trusted_Connection=yes;"
        "TrustServerCertificate=yes;"
    )
    params = urllib.parse.quote_plus(conn_str)
    return create_engine(f"mssql+pyodbc:///?odbc_connect={params}", fast_executemany=True)