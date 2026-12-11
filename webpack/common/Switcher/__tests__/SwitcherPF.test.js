import React from 'react';
import { render, screen, fireEvent } from '@testing-library/react';
import SwitcherPF from '../SwitcherPF';

describe('SwitcherPF', () => {
  const buildProps = (overrides = {}) => ({
    id: 'test-id',
    label: 'Test Label',
    tooltip: 'Test tooltip',
    onChange: jest.fn(),
    ...overrides,
  });

  it('renders the switch', () => {
    render(<SwitcherPF {...buildProps()} />);
    expect(screen.getByRole('switch')).toBeTruthy();
  });

  it('renders the label text', () => {
    render(<SwitcherPF {...buildProps()} />);
    expect(screen.getAllByText('Test Label').length).toBeGreaterThan(0);
  });

  it('is checked by default', () => {
    render(<SwitcherPF {...buildProps()} />);
    expect(screen.getByRole('switch').checked).toBe(true);
  });

  it('respects isChecked prop', () => {
    render(<SwitcherPF {...buildProps({ isChecked: false })} />);
    expect(screen.getByRole('switch').checked).toBe(false);
  });

  it('respects isDisabled prop', () => {
    render(<SwitcherPF {...buildProps({ isDisabled: true })} />);
    expect(screen.getByRole('switch').disabled).toBe(true);
  });

  it('calls onChange when toggled', () => {
    const onChange = jest.fn();
    render(<SwitcherPF {...buildProps({ onChange })} />);
    fireEvent.click(screen.getByRole('switch'));
    expect(onChange).toHaveBeenCalledTimes(1);
  });
});
