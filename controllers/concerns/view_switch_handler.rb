module ViewSwitchHandler
  def toggle_main_view
    @verb_table_view_active = !@verb_table_view_active
    trigger_view_switch_animation if respond_to?(:trigger_view_switch_animation, true)

    if @active_focus == :menu
      target_focus = @menu_origin_focus || @cockpit_panel_anchor || :tree
      target_focus = :tree unless %i[tree table].include?(target_focus)
      @active_focus = target_focus
      @last_focus = target_focus
      @menu_dropdown_open = false
      @menu_submenu_pinned = false
    end

    true
  end

  def activate_verb_table_view
    return true if @verb_table_view_active == true

    @verb_table_view_active = true
    trigger_view_switch_animation if respond_to?(:trigger_view_switch_animation, true)
    true
  end

  def activate_tree_table_panel(panel)
    return false unless %i[tree table].include?(panel)

    was_verb_table_active = @verb_table_view_active == true
    @verb_table_view_active = false
    trigger_view_switch_animation if was_verb_table_active && respond_to?(:trigger_view_switch_animation, true)

    previous_focus = @active_focus
    @active_focus = panel
    @last_focus = panel
    @menu_dropdown_open = false
    @menu_submenu_pinned = false
    @active_submenu_idx = 0
    @tree.refresh_nodes if @tree&.respond_to?(:refresh_nodes)

    finalize_navigation_switch(previous_focus) if respond_to?(:finalize_navigation_switch, true)
    true
  end
end
