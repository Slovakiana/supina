"""Console-only homepage. Legacy tools remain in legacy_lab.py."""
import streamlit as st
from brain_console import render

st.set_page_config(page_title="Šupina Brain Console",page_icon=">_",layout="wide")
render()
